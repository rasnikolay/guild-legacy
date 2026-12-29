extends "res://verification/bag_scale.gd"

var bag: Control


func _choose(item: Dictionary) -> bool:
	for line in bag._list.get_children():
		var inspect: Button = line.get_node("Inspect")
		if inspect.get_meta("item") != item.id: continue
		if not _press_mouse(inspect): return false
		await process_frame
		return _check(inspect.has_focus() and bag._selected == item.id, "Должна открыться выбранная вещь")
	return _check(false, "В стартовой сумке должна быть плитка вещи")


func _positions(notice: bool) -> bool:
	var window := Rect2(Vector2.ZERO,Vector2(root.size)).grow(1)
	var panel := _physical(bag._panel)
	if not _check(window.encloses(panel) and bag._message.is_visible_in_tree() == notice,
			"Панель должна помещаться в окно и учитывать уведомление"): return false
	if notice and not _check(window.encloses(_physical(bag._message)) and not panel.intersects(_physical(bag._message)),
			"Уведомление должно оставаться под панелью"): return false
	var occupied: Array[Control] = []
	for node: Control in bag._panel.get_children():
		if not node.is_visible_in_tree() or (node == bag._pair and node.size.y == 0): continue
		var rect := _physical(node)
		if not _check(rect.has_area() and panel.grow(1).encloses(rect), "За границей свойств · " + str(node.name)): return false
		if node is BaseButton and not _check(rect.size.y >= 39.9, "Малая высота кнопки · " + str(node.name)): return false
		for other in occupied:
			if not _check(not rect.intersects(_physical(other)), "Пересечение · %s и %s" % [node.name,other.name]): return false
		occupied.append(node)
	return _check(bag._gear in occupied and bag._forge in occupied and bag._details in occupied,
			"Свойства и кнопки снаряжения и кузницы должны оставаться на экране")


func _score(item: Dictionary) -> bool:
	var strip: Control = bag._score
	if not item.owner.is_empty():
		return _check(not strip.visible, "На надетой вещи не должна оставаться оценка свободной")
	for label: Label in strip.get_children():
		if not _check(label.is_visible_in_tree() and _physical(strip).grow(1).encloses(_physical(label)),
				"Подпись должна помещаться в полосу оценки · " + str(label.name)): return false
	return _check(item.has("score") and strip.get_node("Before").text == item.score.before
			and strip.get_node("After").text == item.score.after and strip.get_node("Delta").text == item.score.delta,
			"Вместе со сравнением должна сохраняться оценка выбранной вещи")


func _scroll_properties() -> bool:
	var bar: VScrollBar = bag._details.get_v_scroll_bar()
	if bag._details.get_content_height() <= bag._details.size.y:
		return _check(root.size.y != 416 or not bag._message.visible,
				"Для проверки прокрутки с уведомлением нужно полное описание")
	if not _check(bar.visible and bar.page > 0 and bar.max_value > bar.page,
			"Для длинного описания нужна прокрутка"): return false
	var list_y: int = bag._scroll.scroll_vertical
	bag._details.grab_focus()
	while bar.value + bar.page < bar.max_value - 1:
		var before := bar.value
		_key(KEY_PAGEDOWN)
		await process_frame
		if not _check(bar.value > before and bag._details.has_focus() and bag._scroll.scroll_vertical == list_y,
				"PageDown должен двигать только свойства до последней строки"): return false
	while bar.value > 0:
		var before := bar.value
		_key(KEY_PAGEUP)
		await process_frame
		if not _check(bar.value < before, "PageUp должен возвращать к названию"): return false
	_key(KEY_LEFT)
	await process_frame
	var focused := root.gui_get_focus_owner()
	return _check(focused != null and focused.get_meta("item","") == bag._selected,
			"Из описания фокус должен вернуться к выбранной плитке")


func _short(item: Dictionary, text: String) -> bool:
	if not _check(bag._pair.size.y == 0 and not bag._pair.get_node("BagName").is_visible_in_tree(),
			"В низкой панели иллюстрация должна уступить место тексту"): return false
	var points: int = bag._details.get_theme_font_size("normal_font_size")
	var scale: float = (root.get_final_transform() * bag._details.get_global_transform()).get_scale().y
	if not _check(points * scale >= (17.9 if root.content_scale_factor > 1 else 15.9)
			and bag._details.get_visible_line_count() > 0, "Должна помещаться строка свойств в выбранном масштабе"): return false
	# Ранг встречается и в смете. Проверяем его рядом с номером самой вещи.
	var identity := text.get_slice("\n",1)
	if not _check(item.name in text and item.stat in text and item.rank in identity
			and item.quality in identity and "№" + item.id in identity,
			"Без иллюстрации нужны полное название, ранг, редкость и характеристика"): return false
	if item.owner.is_empty():
		if not _check(not item.comparison.is_empty() and not item.metric.is_empty() and item.metric in text
				and item.comparison.front().after in text,
				"Сравнение с надетым должно оставаться в свойствах"): return false
	elif not _check(item.owner in text, "В свойствах должен быть владелец"): return false
	return await _scroll_properties()


func _restored(item: Dictionary, text: String) -> bool:
	var pair: Control = bag._pair
	var title: Label = pair.get_node("BagName")
	if not _check(pair.size.y >= 126 and title.is_visible_in_tree() and item.name in title.accessibility_name
			and pair.get_node("BagQuality").is_visible_in_tree() and pair.get_node("BagQuality").text == item.quality,
			"При возврате на широкий экран должна восстановиться карточка выбранной вещи"): return false
	if not item.owner.is_empty():
		return _check(pair.get_node("Owner").is_visible_in_tree() and pair.get_node("Owner").text == item.owner
				and item.stat in text, "Для надетой вещи нужно вернуть владельца и сохранить характеристику")
	return _check(pair.get_node("WornName").is_visible_in_tree() and pair.shows_stat()
			and pair.get_node("BagStat").text + " " + pair.get_node("BagStatAmount").text.get_slice(" ",0) == item.stat,
			"Должно восстановиться сравнение с характеристикой выбранной вещи")


func _window(item: Dictionary, size: Vector2i, notice: bool) -> bool:
	root.size = size
	bag._message.text = "Проверка расположения свойств" if notice else ""
	for i in 4: await process_frame
	if not _positions(notice) or not _score(item): return false
	var text: String = bag._details.get_parsed_text()
	if not _check(bag._selected == item.id and "№" + item.id in text,
			"В свойствах должен сохраниться номер выбранного экземпляра"): return false
	if size.x == 740: return await _short(item,text)
	return _restored(item,text)


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and home.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == home and OS.get_user_data_dir().begins_with(home + "/"),
			"Нужны учебный HOME и Dummy"): return
	root.size = Vector2i(1280,720)
	if not await _start(): return
	if not _press_mouse(game.get_node("Home")._entrances.store) or not await _page("bag"): return
	bag = game.get_node("Bag")
	var rows: Array = bag._rows.values()
	var stock := rows.filter(func(row): return row.slot == 0 and row.owner_id.is_empty())
	var worn := rows.filter(func(row): return row.slot == 0 and row.owner_id == game.snapshot.hero_id)
	if not _check(not stock.is_empty() and worn.size() == 1, "Нужны стартовые мечи на герое и в сумке"): return
	for item in [stock.front(),worn.front()]:
		if not await _choose(item): return
		for zoom in [1.0,1.25]:
			root.content_scale_factor = zoom
			for height in [480,416]:
				for notice in [false,true]:
					if not await _window(item,Vector2i(740,height),notice): return
			if not await _window(item,Vector2i(1280,720),false): return
	print("GL_BAG_HEIGHT_OK")
	quit(0)
