extends "res://verification/wardrobe.gd"


func _run() -> void:
	root.size = Vector2i(1710,1040)
	home.heroes.append({"id":"1","level":1,"attack":12,"health":40,"busy_reason":"","name":"Герой"})
	gear = Gear.instantiate()
	root.add_child(gear)
	gear.heroes.present(home)
	gear.forge_requested.connect(func(key): commands.append(gear.item_request(key,"forge")))
	for hand in [12,13]:
		gear.present(_view(12))
		await process_frame
		if not _tap(gear._rings[hand-12]): return
		if not _tap(gear._forge): return
		if not _check(commands == [{"op":"forge","key":"item-"+TARGET,"slot":hand}],"позиция сравнения в кузнице"): return
		commands.clear()
		gear.show_error("Отклонено")
	if not await _busy_stock(): return
	bag.free()
	gear.free()
	print("GL_FORGE_SLOT_OK")
	quit(0)


func _busy_stock() -> bool:
	var view := _view(12)
	view.busy_reason="Занят"
	for row in view.rows+view.slots[12].items+view.slots[13].items:
		row.busy_reason=view.busy_reason
		row.can_equip=false
		row.rank="+0"
	gear.present(view)
	await process_frame
	if not _check(gear._forge.disabled,"без разрешения остаётся старый запрет"): return false
	for row in view.rows+view.slots[12].items+view.slots[13].items:
		row.can_forge_from_stock=true
	gear.present(view)
	await process_frame
	if not _check(gear._equip.disabled and gear._trial.disabled and gear._pin.disabled,"занятость при примерке"): return false
	if not _tap(gear._forge): return false
	if not _check(commands.size()==1 and commands.pop_back().key=="item-"+TARGET,"тот же номер с карточки"): return false
	gear.hide()
	bag=Bag.new()
	root.add_child(bag)
	bag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bag.requested.connect(func(data): commands.append(data))
	view.merge({"metal":"4","message":"","code":"ready",
		"sharpen_prices":{"limit":"+3","by_rank":{"+0":{"gold":3,"metal":2,"next":"+1"}}}})
	bag.begin(false,false)
	bag.present(view,{"gold":"5"})
	bag._inspect(TARGET)
	await process_frame
	var text: String=bag._estimate.text if bag._estimate.is_visible_in_tree() else bag._details.get_parsed_text()
	if not _check("золото 3, металл 2" in text,"доступна цена для складской вещи"): return false
	if not _tap(bag._forge): return false
	return _check(commands.size()==1 and commands.pop_back().key=="item-"+TARGET,"тот же номер из описи")
