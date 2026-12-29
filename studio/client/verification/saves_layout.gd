extends "res://verification/desktop_entry.gd"

var saves: Control


func _inside(nodes: Array) -> bool:
	var viewport := Rect2(Vector2.ZERO, Vector2(root.size)).grow(1)
	var occupied: Array[Rect2] = []
	for node: Control in nodes:
		if not node.is_visible_in_tree(): continue
		var bounds: Rect2 = root.get_final_transform() * node.get_global_rect()
		if not _check(viewport.encloses(bounds), "Элемент кампаний вышел за край окна " + str(node.name)):
			return false
		for other in occupied:
			# У смежных подписей общая граница после масштабирования расходится на доли пикселя.
			if not _check(not bounds.grow(-0.01).intersects(other), "У элемента %s перекрываются области %s и %s при %s" % [node.name, bounds, other, root.size]):
				return false
		occupied.append(bounds)
	return true


func _geometry() -> bool:
	for width in [1280, 740, 1280, 820, 970, 740]:
		for zoom in [1.25, 1.0, 1.1]:
			root.content_scale_factor = zoom
			root.size = Vector2i(width, 720)
			for i in 3: await process_frame
			var rect: Rect2 = root.get_final_transform() * saves._board.get_global_rect()
			if not _check(absf(rect.size.y - 720) < 3 and absf(rect.size.x - width) < 3,
					"Страница кампаний должна занимать всю высоту и ширину окна"): return false
			if not _inside([saves._heading_label, saves._campaigns, saves._count, saves._title,
					saves._new, saves._import, saves._backup, saves._export, saves._details,
					saves._open, saves._confirm, saves._create, saves._notice, saves._back, saves._settings,
					saves._list, saves._guild, saves._guild_label, saves._founder, saves._founder_label,
					saves._question, saves._safety, saves._crest_name, saves._crest_guild]):
				return false
	return true


func _run() -> void:
	var aspect := root.content_scale_aspect
	game = preload("res://studio/main.tscn").instantiate()
	game.muted = true
	var dir := OS.get_cmdline_user_args()[0].simplify_path()
	if not _check(dir.get_file().begins_with("gl-studio-") and FileAccess.file_exists(dir.path_join(".gl-test")),
			"Проверке нужна изолированная кампания"): return
	game.studio_root = dir.path_join("r02-studio-v4")
	root.add_child(game)
	if not await _page("home") or not await _wait_for_camera(): return
	_click(game.get_node("Home")._buttons.saves)
	if not await _page("saves"): return
	saves = game.get_node("Saves")
	if not await _geometry(): return
	_click(saves._new)
	saves._guild.text = "Маяк"
	saves._founder.text = "Рен"
	if not await _geometry(): return
	if not _check(saves._guild.text == "Маяк" and saves._founder.text == "Рен" and saves._guild.has_focus(),
			"Изменение размера должно сохранить введённые имена и фокус"): return
	_key(KEY_ESCAPE)
	await process_frame
	saves.present({"rows":saves._data, "preview":{"label":"Маяк", "detail":"Запись", "key":"qa", "note":"Копия"}})
	if not await _geometry(): return
	if not _check(saves._back.has_focus() and saves._confirm.visible and not saves._import.visible,
			"В копии доступны только отмена и подтверждение"): return
	saves.hide()
	if not _check(root.content_scale_aspect == aspect, "После списка надо вернуть исходный режим окна"): return
	print("GL_SAVES_LAYOUT_OK")
	quit(0)
