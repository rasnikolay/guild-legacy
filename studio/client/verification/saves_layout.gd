extends "res://verification/desktop_entry.gd"

var saves: Control


# Учебные ответы для проверки и съёмки через Saves.present(sample(...)).
static func sample(pose := "list") -> Dictionary:
	var offset := int(Time.get_time_zone_from_system().bias) * 60
	var current := {
		"key":"one", "current":true, "valid":true, "label":"Маяк", "number":"Кампания №1",
		"detail":"Рен · Уровень 17\nДома · Побед 42\nЗапись №103",
		"meta":{"founder":"Рен", "founder_level":17.0, "guild_level":6,
			"created_at":Time.get_unix_time_from_datetime_string("2026-12-19T00:05:00") - offset,
			"last_played_at":Time.get_unix_time_from_datetime_string("2026-12-28T21:40:00") - offset},
	}
	var old := {
		"key":"two", "current":false, "valid":true, "label":"Пристань", "number":"Кампания №2",
		"detail":"Ива · Уровень 5\nДома · Побед 9\nЗапись №24",
		"meta":{"founder":"Ива", "founder_level":5, "guild_level":2,
			"created_at":null, "last_played_at":null},
	}
	var legacy := {
		"key":"three", "current":false, "valid":true, "label":"Берег", "number":"Кампания №3",
		"detail":"Ян · Уровень 7\nДома · Побед 12\nЗапись №37",
	}
	var view := {"rows":[current, old, legacy]}
	if pose in ["preview", "backup"]:
		view.preview = {"label":old.label, "key":"copy", "note":"Отдельная копия кампании.",
			"detail":old.detail, "meta":old.meta.duplicate()}
		if pose == "backup":
			view.preview.meta.last_played_at = current.meta.created_at
			view.preview.note = "Резервная запись. Текущая кампания останется на месте."
	elif pose == "long":
		var long_row := current.duplicate(true)
		current.current = false
		long_row.key = "four"
		long_row.label = "Гильдия у дальнего северного берега"
		long_row.number = "Продолжение №1234567"
		long_row.meta.founder = "Александра Северная из Дальней Гавани"
		long_row.detail = long_row.meta.founder + " · Уровень 17\nДома · Побед 123456789\nЗапись №987654321"
		view.rows.append(long_row)
	return view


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
			if not saves._list.visible: continue
			var details: RichTextLabel = saves._details
			if not _check(details.get_content_width() <= details.size.x + 1,
					"Сведения должны помещаться по ширине"): return false
			var row: Button = saves._buttons[saves._index]
			if row.has_focus() and not _check(saves._list.get_global_rect().grow(1).encloses(row.get_global_rect()),
					"Выбранная строка должна оставаться видимой после изменения размера"): return false
			if not _check(not details.get_v_scroll_bar().visible,
					"Сводка выбранной кампании должна помещаться без прокрутки"): return false
			for label: Label in row.get_children():
				# Длинное название сокращается в списке, полностью оно есть справа.
				if label.text == saves._data[saves._index].label: continue
				var font := label.get_theme_font(&"font")
				var extent := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
						label.get_theme_font_size(&"font_size"))
				if not _check(extent.x <= label.size.x and extent.y <= label.size.y,
						"Подпись должна быть видна целиком " + label.text): return false
	return true


func _catalogue() -> bool:
	saves.present(sample())
	var row: Button = saves._buttons[0]
	if not _check(row.get_children().any(func(node): return node.text == "28.12.2026  21:40")
			and row.accessibility_description.count("Рен") == 1,
			"В строке списка должны быть время входа и описание без повтора имени"): return false
	var text: String = saves._details.get_parsed_text()
	if not _check("Создана\t19.12.2026  00:05" in text and "Последний вход\t28.12.2026  21:40" in text,
			"Даты должны учитывать местное время"): return false
	if not _check("Основатель\tРен" in text and "Уровень основателя\t17" in text and "Уровень гильдии\t6" in text
			and text.count("Рен") == 1 and "Дома · Побед 42\nЗапись №103" in text,
			"Описание должно сохранить прогресс и показать уровень основателя один раз"): return false
	if not await _geometry(): return false
	_key(KEY_DOWN)
	if not _check(saves._buttons[1].has_focus() and saves._details.get_parsed_text().count("\t—") == 2,
			"У прежней кампании обе даты должны оставаться неизвестными"): return false
	_key(KEY_END)
	if not _check(saves._data[2].detail in saves._details.get_parsed_text(),
			"Без meta должно остаться прежнее описание"): return false
	saves.present(sample("long"))
	if not await _geometry(): return false
	if not _check(saves._buttons[3].has_focus() and saves._data[3].meta.founder in saves._details.get_parsed_text(),
			"После смены масштаба должны сохраниться выбор и длинное имя"): return false
	var overflow := sample()
	overflow.rows[0].detail += "\n" + "Дополнительные сведения\n".repeat(12)
	saves.present(overflow)
	await process_frame
	var bar: VScrollBar = saves._details.get_v_scroll_bar()
	_key(KEY_PAGEDOWN)
	if not _check(bar.value > 0 and saves._buttons[0].has_focus(),
			"PgDn должен прокрутить подробности, сохранив фокус строки"): return false
	_key(KEY_PAGEUP)
	if not _check(bar.value == 0, "PgUp должен вернуть начало описания"): return false
	_key(KEY_END)
	_key(KEY_HOME)
	_key(KEY_TAB)
	return _check(saves._index == 0 and saves._open.has_focus(), "Tab должен перейти к открытию выбранной кампании")


func _copy() -> bool:
	saves.present(sample("preview"))
	if not await _geometry(): return false
	var text: String = saves._details.get_parsed_text()
	if not _check("Ива" in text and "Уровень гильдии\t2" in text and text.count("\t—") == 2
			and "2026" not in text and "Рен" not in text, "В копии должны быть только её собственные сведения"): return false
	if not _check(saves._back.has_focus() and saves._confirm.visible and not saves._import.visible,
			"В копии доступны только отмена и подтверждение"): return false
	_key(KEY_TAB)
	if not _check(saves._confirm.has_focus(), "Tab должен перейти от отмены к подтверждению копии"): return false
	saves.present(sample("backup"))
	text = saves._details.get_parsed_text()
	if not _check("Создана\t—" in text and "Последний вход\t19.12.2026  00:05" in text,
			"Известное время входа не должно подменять дату создания"): return false
	var legacy := sample("preview")
	legacy.preview.erase("meta")
	saves.present(legacy)
	return _check(legacy.preview.detail in saves._details.get_parsed_text(),
			"При просмотре прежней копии должно сохраниться всё описание")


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
	if not await _catalogue(): return
	_click(saves._new)
	saves._guild.text = "Маяк"
	saves._founder.text = "Рен"
	if not await _geometry(): return
	if not _check(saves._guild.text == "Маяк" and saves._founder.text == "Рен" and saves._guild.has_focus(),
			"Изменение размера должно сохранить введённые имена и фокус"): return
	_key(KEY_ESCAPE)
	await process_frame
	if not await _copy(): return
	saves.hide()
	if not _check(root.content_scale_aspect == aspect, "После списка надо вернуть исходный режим окна"): return
	print("GL_SAVES_LAYOUT_OK")
	quit(0)
