extends "res://verification/loot_route.gd"

var gear


func _preset(save: bool) -> bool:
	if not _tap(gear._open_sets): return false
	var sets = gear._sets
	if not _tap(sets._save if save else sets._apply) or not await _page("gear"): return false
	if not _tap(sets._confirm) or not await _page("gear"): return false
	_key(KEY_ESCAPE)
	return _check(not sets.visible and sets._rows[0].matches_current,"набор должен совпадать с надетым")


func _miss_confirm() -> bool:
	var revision: String = game.snapshot.revision
	var count := [0]
	var record := func(_request): count[0] += 1
	gear.loadout_requested.connect(record)
	for width in [1280,740]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			var button: Button = gear._choice.buttons.back()
			for down in [true,false]:
				var event := InputEventMouseButton.new()
				event.position = _bounds(button).get_center() if down else Vector2(26,26)
				event.global_position = event.position
				event.pressed = down
				event.button_index = MOUSE_BUTTON_LEFT
				root.push_input(event,false)
			await process_frame
			if not _check(gear._choice.visible and game.snapshot.revision == revision and game.pending == ""
					and count[0] == 0,"отпускание за пределами окна не подтверждает подбор"): return false
	gear.loadout_requested.disconnect(record)
	return true


func _panel() -> bool:
	var sheet: Control = gear._fitting.sheet
	var note: Label = sheet.get_node("PreviewNote")
	for width in [1280,740]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			var bounds := _bounds(sheet)
			if not _check(Rect2(Vector2.ZERO,root.size).encloses(bounds) and note.get_visible_line_count() == 2
					and bounds.encloses(_bounds(note)), "Пояснение должно помещаться в окне подбора"): return false
			var occupied := [_bounds(note)]
			for button: Button in gear._fitting.buttons:
				var room := button.size.x - button.get_theme_stylebox("normal").get_minimum_size().x
				var px := button.get_theme_font_size("font_size")
				var line := button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
				var rect := _bounds(button)
				if not _check(line <= room and bounds.encloses(rect) and button.is_visible_in_tree(),
						"Действие подбора должно помещаться целиком · "+button.text): return false
				for other: Rect2 in occupied:
					if not _check(not other.intersects(rect),"Кнопки и пояснение не должны перекрываться"): return false
				occupied.append(rect)
	var goal: String = gear._goal.text
	_key(KEY_ENTER)
	if not _check(gear._choice.visible and gear._choice.source == gear._goal,"Enter должен открыть цели"): return false
	_key(KEY_DOWN)
	var option: int = gear._choice.buttons.find(root.gui_get_focus_owner())
	gear.begin_refresh()
	gear.refresh_live(gear.heroes.portrait_data,gear._latest)
	if not _check(option >= 0 and gear._choice.visible and gear._fitting.visible and gear._choice.buttons[option].has_focus(),
			"Обновление должно сохранить фокус в открытом списке целей"): return false
	_key(KEY_ESCAPE)
	return _check(gear._goal.has_focus() and gear._goal.text == goal and not gear._choice.visible and gear._fitting.visible,
			"Отмена выбора цели должна вернуть фокус в панель и сохранить цель")


func _run() -> void:
	if not await _start(): return
	if not _tap(game.get_node("Home")._buttons.gear) or not await _page("gear"): return
	gear = game.get_node("Gear")
	await _resize(740,1.25)
	if gear._worn(0).id != "1":
		var index: int = gear._index_of(gear._catalog.rows,"1")
		if not _check(index >= 0,"исходный клинок должен быть в сумке"): return
		if gear._board.narrow and not _tap(gear._inventory_tab): return
		if not _tap(gear._rows[index]) or not _tap(gear._equip) or not await _page("gear"): return
	var before: String = gear._worn(0).id
	if not await _preset(true): return
	var selected: String = gear.selected_item_id()
	gear._fit_menu.grab_focus()
	_key(KEY_ENTER)
	await process_frame
	if not _check(gear._fitting.visible and gear._goal.has_focus(),"Фокус должен перейти к цели"): return
	if not await _panel(): return
	_key(KEY_DOWN)
	if not _check(gear._fit.has_focus(),"Стрелка должна выбрать подбор для героя"): return
	_key(KEY_ESCAPE)
	if not _check(gear._fit_menu.has_focus() and not gear._fitting.visible and gear.selected_item_id() == selected,
			"Esc должен закрыть подбор и сохранить вещь"): return
	if not _tap(gear._fit_menu) or not _tap(gear._goal): return
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	if not _tap(gear._fit) or not await _page("gear"): return
	if not _check(not gear._offer.rows.is_empty(),"нужна замена"): return
	var receiver: String = gear._offer.rows[0].hero_name
	if not await _miss_confirm(): return
	if not _tap(gear._choice.buttons.back()) or not await _page("gear"): return
	var after: String = gear._worn(0).id
	gear._hover(0)
	if not _check(before == "1" and after == "2" and receiver in gear._board.result and not gear._undo.disabled,
			"наведение сохраняет итог и отмену"): return
	if not _tap(gear._more): return
	var description: String = gear._choice.list.get_child(0).text
	if not _check(receiver in description and "№"+before in description and "№"+after in description,
			"подтверждённая замена с получателем"): return
	_key(KEY_ESCAPE)
	if not await _preset(false): return
	if not _check(gear._worn(0).id == before and gear._undo.disabled,"вернулся прежний состав"): return
	if not _tap(gear._more): return
	if not _check(gear._board.result.is_empty() and gear._choice.heading.text != "Подбор применён"
			and gear._choice.list.get_child(0).text != description,"после применения набора устаревшего итога быть не должно"): return
	print("GEAR_FIT_OK")
	quit(0)
