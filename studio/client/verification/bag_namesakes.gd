extends "res://verification/founder_name_entry.gd"

var bag: Control


func _picker() -> bool:
	var menu = bag.heroes
	var id: String = game.snapshot.hero_id
	var expected := "№%s · %s" % [id, companion.name]
	if not _check(menu.current.id == id and menu.text.begins_with(expected)
			and menu.tooltip_text.begins_with(expected) and menu.accessibility_name.contains(expected),
			"Выбранный тёзка и подсказка должны содержать номер"): return false
	for i in menu.item_count:
		var tag := "№%s · %s" % [menu.get_item_metadata(i), companion.name]
		if not _check(menu.get_item_text(i).begins_with(tag) and menu.get_popup().get_item_tooltip(i).begins_with(tag),
				"Пункт выбора должен называть номер героя"): return false
	return true


func _owners() -> bool:
	var found := {}
	for line in bag._list.get_children():
		var inspect: Button = line.get_node("Inspect")
		var row: Dictionary = bag._rows[inspect.get_meta("item")]
		if row.owner_id.is_empty(): continue
		var tag := "№%s · %s" % [row.owner_id, companion.name]
		var labels := inspect.find_children("*", "Label", false, false)
		inspect.grab_focus()
		if not _check(labels.any(func(label): return label.text.contains(tag))
				and inspect.tooltip_text.contains(tag) and inspect.accessibility_name.contains(tag)
				and bag._details.get_parsed_text().contains("Владелец · " + tag),
				"Подпись, подсказка и карточка должны различать владельца №" + row.owner_id): return false
		found[row.owner_id] = true
	return _check(found.has_all([game.snapshot.founder_id, companion.id]), "Снаряжение обоих тёзок")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and AudioServer.get_driver_name() == "Dummy" and OS.get_user_data_dir().begins_with(home + "/")
			and OS.get_cmdline_user_args() == PackedStringArray([home.path_join("gl-studio-bag")]),
			"Нужны Dummy и изолированный HOME"): return
	root.size = Vector2i(1280,720)
	if not await _start(): return
	yard = game.get_node("Home")
	if not await _hire() or not await _open(): return
	_type(companion.name)
	_key(KEY_ENTER)
	if not await _page("home"): return
	_key(KEY_ESCAPE)
	if not _check(game.snapshot.heroes[0].level == game.snapshot.heroes[1].level
			and game.snapshot.founder == companion.name, "Два тёзки одного уровня"): return
	game._send({"op":"bag"})
	if not await _page("bag"): return
	bag = game.get_node("Bag")
	for width in [740, 1280, 1710]:
		for scale in [1.0, 1.25]:
			root.size = Vector2i(width, 720)
			root.content_scale_factor = scale
			root.size_changed.emit()
			for i in 4: await process_frame
			if not _picker() or not _owners(): return
			var before: String = game.snapshot.hero_id
			var item: String = bag._selected
			_click(bag.heroes)
			for key in ([KEY_DOWN, KEY_ENTER] if before == companion.id else [KEY_DOWN, KEY_DOWN, KEY_ENTER]):
				await process_frame
				_key(key)
			if not await _page("bag"): return
			if not _check(game.snapshot.hero_id != before and bag._selected == item,
					"Смена героя с клавиатуры сохраняет номер вещи") or not _picker() or not _owners(): return
	print("GL_BAG_NAMESAKES_OK")
	quit()
