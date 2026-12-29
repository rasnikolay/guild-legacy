extends "res://verification/desktop_entry.gd"

# Тот же реальный адаптер, что во дворе. Вводим координаты физического окна.
func _bounds(button: Control) -> Rect2:
	return root.get_final_transform() * button.get_global_rect()


func _mouse(point: Vector2, twice := false) -> void:
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		event.double_click = twice and down
		root.push_input(event,false)


func _visible(button: Button) -> bool:
	return button.is_visible_in_tree() and not button.disabled and Rect2(Vector2.ZERO,root.size).grow(1).encloses(_bounds(button))


func _tap(button: Button) -> bool:
	if not _check(_visible(button),"недоступная кнопка " + str(button.name)): return false
	_mouse(_bounds(button).get_center())
	return true


func _resize(width: int, zoom: float) -> void:
	root.size = Vector2i(width,720)
	root.content_scale_factor = zoom
	for frame in 5: await process_frame


func _scales(button: Button, controls: Array) -> bool:
	var wide := OS.get_environment("GL_TEST_WIDE") == "1"
	for width in ([740,1280] if wide else [1280,740]):
		for zoom in ([1.25,1.1,1.0] if wide else [1.0,1.1,1.25]):
			await _resize(width,zoom)
			for other in controls:
				if not _check(_visible(other),"выход за границы %d × %s · %s" % [width,zoom,other.name]): return false
			if not _check(button.has_focus(),"потерян фокус " + str(button.name)): return false
	return true


# На стенде геометрии и подписей открываем все разделы только в копии ответа.
# Игровая сессия сохраняет исходный прогресс, ни одного приказа не отправляем.
func _all_sections(page: Control) -> void:
	var road: Dictionary = page.view.duplicate(true)
	road.chapter = road.regions.size()
	road.cleared = road.chapter * 40
	road.goal = 0
	road.receipt = null
	page.present(road, game.snapshot, false, true)


func _select_stage(page: Control, stage: int) -> bool:
	var chapter := (stage - 1) / 40 + 1
	if not page.world.visible and page.chapter != chapter:
		if not _tap(page.labels.get_node("Back")): return false
	if page.world.visible:
		_key(KEY_HOME)
		var count: int = (page.world.stage - 1) / 40 + 1 - chapter
		if not _check(count >= 0, "нужна доступная глава"): return false
		for i in count: _key(KEY_LEFT)
		if not _tap(page.world.get_node("Go")): return false
	if not _check(page.board.visible and page.chapter == chapter, "выбрана своя глава с карты"): return false
	page._pick(stage)
	return _check(page.selected == stage and not page.world.visible, "выбор этапа в главе")


func _prepare() -> bool:
	game._send({"op":"saves"})
	if not await _page("saves"): return false
	game._send({"op":"create","guild":"Гильдия","founder":"Основатель"})
	if not await _page("home"): return false
	if not _tap(game.get_node("Home")._entrances.gate) or not await _page("chapters"): return false
	var page = game.get_node("Chapters")
	if not _tap(page.world.get_node("Go")): return false
	if page.view.copy:
		if not _tap(page.labels.get_node("Action")) or not await _page("saves"): return false
		if not _tap(game.get_node("Saves")._confirm) or not await _page("chapters"): return false
		if page.world.visible and not _tap(page.world.get_node("Go")): return false
	if not _tap(page.labels.get_node("Action")) or not _check(page.lineup.visible, "подготовка боя"): return false
	if not _tap(page.lineup.start) or not await _page("chapters"): return false
	if not await _finish_first(page): return false
	_key(KEY_ESCAPE)
	if not _tap(page.field.layer.get_child(0)): return false
	return _check(page.selected == 1 and page.target > 1, "выбор пройденного этапа")


func _missing(attempt: Dictionary, hero: String) -> bool:
	var sample = preload("res://r02/receipt/receipt.tscn").instantiate()
	root.add_child(sample)
	var result := attempt.duplicate(true)
	result.has_find = false
	result.find_id = ""
	sample.present(result,"",hero)
	var ok := _check(not sample._gear.visible and sample.find_origin.is_empty(),"нет перехода к несуществующей вещи")
	sample.free()
	return ok


func _duplicates(gear: Control, source: Dictionary) -> bool:
	var sample = preload("res://r02/gear/gear.tscn").instantiate()
	root.add_child(sample)
	var view := {"slots":gear._data.duplicate(true),"hero_id":source.hero_id,"hero_name":"Основатель",
		"focus_id":source.item_id,"find_retry":source.duplicate(true),
		"find_compare":{"hero_id":source.hero_id,"worn_id":gear._worn_id,
			"focus_id":source.item_id,"items":gear._options.values().duplicate(true)}}
	var slot: Dictionary = view.slots[gear._slot]
	var same: Dictionary = gear._chosen().duplicate(true)
	same.id = "9007199254740993"
	same.key = "other"
	slot.items.push_front(same)
	var sent := []
	sample.equip_requested.connect(func(key): sent.append(key))
	sample.present(view,source)
	if not _check(sample._review._right.id == source.item_id and sample._review._right.name == same.name,
			"среди тёзок выбран выданный номер"): return false
	sample._equip.pressed.emit()
	sample._equip.pressed.emit()
	if not _check(sent == [gear._chosen().key],"единственный правильный ключ"): return false
	sample.show_error("Отклонено")
	if not _check(sample._review._note.text == "Отклонено" and sample._back.has_focus()
			and not sample._equip.visible,"отказ с возвратом"): return false
	slot.items = [same]
	sample.present(view,source)
	sample._equip.pressed.emit()
	if not _check(not sample._equip.visible and sample._review._right.is_empty() and sent.size() == 1,
			"соседняя строка не заменяет утраченную вещь"): return false
	sample.free()
	return true


func _run() -> void:
	if not await _start(): return
	await _resize(1280,1.0)
	if not await _prepare(): return
	var home = game.get_node("Home")
	var result = game.get_node("Receipt")
	var gear = game.get_node("Gear")
	var board = game.get_node("Map")
	var page = game.get_node("Chapters")
	var line: Array = page._line_for(1)
	var old: Dictionary = page.receipt.duplicate(true)
	_key(KEY_ESCAPE)
	if not _check(page.world.visible,"после этапа должна открыться карта"): return
	_key(KEY_ESCAPE)
	if not await _page("home"): return
	if not _tap(home._buttons.begin) or not await _page("map"): return
	if not await _scales(root.gui_get_focus_owner(),[board._depart]): return
	if not _tap(board._depart) or not await _page("fight"): return
	_key(KEY_4)
	for frame in 1200:
		if game.page != "fight" or not game.last_error.is_empty(): break
		await process_frame
		OS.delay_msec(2)
	if not await _page("receipt"): return
	var source: Dictionary = result.find_origin.duplicate(true)
	if not _check(not source.is_empty() and source.item_id == result._attempt.find_id,"вещь из попытки"): return
	if not await _scales(result._gear,[result._gear,result._back]): return
	var first: Dictionary = game.snapshot.duplicate(true)
	if not _missing(result._attempt,source.hero_id): return
	var point := _bounds(result._gear).get_center()
	if not _tap(result._gear) or not await _page("gear"): return
	_mouse(point,true)
	if not _check(gear._review.visible and gear._review._right.id == source.item_id
			and gear._review._left.id == gear._worn_id and gear._pending == null, "сравнение после двойного щелчка"): return
	if not _duplicates(gear,source): return
	gear._equip.grab_focus()
	if not await _scales(gear._equip,[gear._equip,gear._back,gear._retry,gear._review._full]): return
	_key(KEY_ESCAPE)
	if not await _page("receipt"): return
	if not _check(result._gear.has_focus() and result.find_origin == source and game.snapshot == first,"отказ без изменений"): return
	_key(KEY_ENTER)
	if not await _page("gear"): return
	point = _bounds(gear._equip).get_center()
	if not _tap(gear._equip): return
	_mouse(point,true)
	if not await _page("gear"): return
	if not _check(gear._worn_id == source.item_id and not gear._equip.visible and gear._retry.has_focus()
			and int(game.snapshot.revision) == int(first.revision)+1 and game.snapshot.gold == first.gold
			and game.snapshot.metal == first.metal,"ровно одно надевание"): return
	var equipped: Dictionary = game.snapshot.duplicate(true)
	_key(KEY_ESCAPE)
	if not await _page("receipt"): return
	_key(KEY_ENTER)
	if not await _page("gear"): return
	if not _check(not gear._equip.visible and gear._review._right.id == source.item_id and gear._retry.has_focus(), "повторное открытие"): return
	if not _tap(gear._retry) or not await _page("map"): return
	if not _check(board._party.slots == source.slots and board._retrying and board._retry_original == source.slots
			and board._retry_route == Vector2i(source.route_id,source.difficulty), "подготовка того же маршрута"): return
	if not await _scales(board._depart,[board._depart]): return
	if not _check(game.snapshot == equipped,"подготовка не запускает повтор"): return
	_key(KEY_ESCAPE)
	if not await _page("home"): return
	if not _tap(home._entrances.gate) or not await _page("chapters"): return
	if not _tap(page.world.get_node("Go")): return
	# В ответе глав добавляется campaign_id.
	for key in ["revision","gold","metal","equipment","runs","wins"]:
		if not _check(game.snapshot[key] == equipped[key],"изменение при возврате · "+key): return
	if not _check(page.selected == 1 and page.target > 1 and page._line_for(1) == line and not page._watching
			and page.field.layer.get_child(0).has_focus() and page.receipt == old,
			"возврат к выбранному этапу без отправки"): return
	if not _tap(page.labels.get_node("Action")) or not _tap(page.lineup.start) or not await _page("chapters"): return
	if not _check(page.receipt.last.heroes[0].equipment == equipped.equipment, "повтор с новой экипировкой"): return
	if not _check(not page.receipt.first and page.receipt.last.stage == 1 and page.receipt.wins == 1,"только явный повтор"): return
	print("LOOT_ROUTE_OK")
	quit(0)
