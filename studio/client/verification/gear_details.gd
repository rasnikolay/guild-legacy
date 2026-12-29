extends "res://verification/collection_thresholds.gd"


func _pointer(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion,false)


func _hint(value: String) -> bool:
	for window in root.get_embedded_subwindows():
		if not window.visible: continue
		for label: Label in window.find_children("*","Label",true,false):
			if label.text == value: return true
	return false


func _details(mouse: bool) -> bool:
	var label: Label = gear._board.pair.get_node("BagQuality")
	var id: String = gear.selected_item_id()
	_pointer(_bounds(label).get_center())
	await create_timer(0.9).timeout
	if not _check(_hint(label.tooltip_text), "подсказка части перед открытием описания"): return false
	if mouse:
		_pointer(_bounds(gear._more).get_center())
		if not _tap(gear._more): return false
	else:
		for i in 12:
			if gear._more.has_focus(): break
			_key(KEY_TAB)
		if not _check(gear._more.has_focus(), "переход к описанию без движения мыши"): return false
		_key(KEY_ENTER)
	for i in 3: await process_frame
	if not _check(gear._choice.visible and gear._choice.buttons[0].has_focus() and not _hint(label.tooltip_text),
			"описание должно сразу убрать прежнюю подсказку"): return false
	_key(KEY_PAGEDOWN)
	await create_timer(0.9).timeout
	if not _check(gear._choice.scroll.scroll_vertical > 0 and not _hint(label.tooltip_text),
			"при чтении подсказка не должна появиться снова"): return false
	if mouse:
		if not _tap(gear._choice.buttons[0]): return false
	else:
		_key(KEY_ESCAPE)
	await process_frame
	_pointer(Vector2.ONE)
	return _check(gear._more.has_focus() and not gear._choice.visible and gear._board.pair.visible
			and gear.selected_item_id() == id and commands.is_empty(), "закрыть только описание и сохранить выбор")


func _ring_with_bonus() -> bool:
	var item := _sample(6,8)
	var pair = gear._board.pair
	pair.present(item.slot,item.name,_card("54",item.slot,"1"),item,true,gear._board.text_scale,
			item.collection_change.before)
	if not _check(pair.get_node("NextThreshold").visible and pair.get_node("BagDelta2").visible,
			"У кольца должны помещаться оба порога и все три изменения"): return false
	var boxes: Array[Label] = []
	for label: Label in pair.get_children():
		if not label.visible: continue
		for other in boxes:
			if not _check(not label.get_rect().intersects(other.get_rect()),
					"Подписи кольца не должны перекрываться · "+label.name+" и "+other.name): return false
		boxes.append(label)
	return _fits(pair)


func _run() -> void:
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.loadout_requested.connect(commands.append)
	gear.close_requested.connect(func(): commands.append("close"))
	gear.equip_requested.connect(func(key): commands.append(key))
	var view := _view(12)
	var item := _fixture()
	item.score.hint = "Строка для проверки прокрутки.\n".repeat(18)
	view.rows = [item]
	view.focus_id = item.id
	for key in ["focus_slot","find_compare","ring_find_compare"]: view.erase(key)
	gear.present(view)
	for width in [740,1280]:
		for scale in [1.25,1.1,1.0]:
			await _resize(width,scale)
			gear._active_row().grab_focus()
			if not await _details(false) or not await _details(true): return
			if not _ring_with_bonus(): return
			gear._board.refresh_pair()
	gear.free()
	print("GL_GEAR_DETAILS_OK")
	quit()
