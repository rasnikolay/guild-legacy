extends "res://verification/collection_live.gd"


func _entry() -> Button:
	return game.get_node("Gear")._collections if game.page=="gear" else game.get_node("Chapters").labels.get_node("Collections")


func _read() -> bool:
	for i in 200:
		await process_frame
		if game._collections != null and not game._collections.needs_read and game.pending.is_empty():
			return _check(not game._collections.view.is_empty() and game._collections.view.hero_id==game.snapshot.hero_id,
					"опись выбранного героя")
		OS.delay_msec(2)
	return _check(false,"нет ответа на чтение журнала")


func _open_book() -> bool:
	var last := str(game.page)
	var before: Dictionary = game.snapshot.duplicate(true)
	var entry := _entry()
	var points := entry.get_theme_font_size("font_size")
	var width := entry.get_theme_font("font").get_string_size(entry.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x
	var size := _bounds(entry).size
	if not _check(size.y>=39.99 and points*size.y/entry.size.y>=15.99 and width<=entry.size.x,
			"размер входа %s · %s · %d" % [last,size,points]): return false
	entry.grab_focus()
	_key(KEY_ENTER)
	if not await _read(): return false
	var book = game._collections
	if not _check(game.page==last and game.snapshot==before and book.close_button.has_focus(),"чтение поверх открытой страницы"): return false
	var canvas := Rect2(Vector2.ZERO,root.size).grow(1)
	for node in book.content.find_children("*","Control",true,false):
		if not node.is_visible_in_tree() or not (node is Button or node is Label): continue
		var text_size: float = node.get_theme_font_size("font_size") * root.get_final_transform().get_scale().y
		if not _check(text_size>=15.99 and (not node is Button or _bounds(node).size.y>=39.99),
				"размер в журнале " + str(node.name)): return false
	return _check(canvas.encloses(_bounds(book.sheet)) and book.view.found>0,"журнал в окне")


func _return_to_entry() -> bool:
	if not await _open_book(): return false
	var book = game._collections
	_key(KEY_TAB)
	if not _check(book.is_ancestor_of(root.gui_get_focus_owner()),"фокус не уходит на подложку"): return false
	_key(KEY_ESCAPE)
	if not _check(game._collections==null and _entry().has_focus(),"возврат по Esc"): return false
	if not _tap(_entry()) or not await _read(): return false
	_mouse(Vector2(4,4))
	return _check(game._collections==null and _entry().has_focus(),"подложка возвращает фокус")


func _cancel_read() -> bool:
	var page: String = game.page
	if not _tap(_entry()): return false
	for i in 12:
		if game.pending == "collection_journal": break
		await process_frame
	if not _check(game.pending == "collection_journal","ожидание чтения"): return false
	_key(KEY_ESCAPE)
	if not await _page(page): return false
	return _check(game._collections==null and _entry().has_focus(),"поздний ответ после Esc")


func _hero() -> bool:
	var gear = game.get_node("Gear")
	if not gear._party[1].visible: return true
	for index in [1,0]:
		var id: String = gear.heroes.portrait_data.heroes[index].id
		if not _tap(gear._party[index]) or not await _page("gear"): return false
		if not await _open_book(): return false
		var data: Dictionary = game._collections.view
		if not _check(data.hero_id==id and data.bonus==gear._latest.collection.bonus,"выбранный герой и его итог"): return false
		for family in data.families:
			if not _check(family.count==family.parts.filter(func(part): return part.worn).size(),
					"один зачёт на код"): return false
		_key(KEY_ESCAPE)
	return true


func _after_ack() -> bool:
	if not await _open_book(): return false
	var book = game._collections
	var page: String = game.page
	var ack := {"ok":true,"page":"run_ack","home":game.snapshot.duplicate(true),"view":{}}
	if page=="chapters":
		ack.view = game.get_node("Chapters").view.duplicate(true)
	else:
		game.snapshot.runs = [{"id":"test"}]
	game._settled(ack)
	if not await _read(): return false
	if not _check(game._collections==book and game.page==page and book.is_ancestor_of(root.gui_get_focus_owner()),
			"обновление подложки и повторное чтение"): return false
	_key(KEY_ESCAPE)
	return _check(_entry().has_focus(),"обновлённая кнопка под журналом")


func _visit() -> bool:
	if not await _open_book(): return false
	var book = game._collections
	if game.page == "chapters":
		_key(KEY_LEFT)
		for i in 3: await process_frame
	var family: Dictionary = book.view.families[book._index]
	var part: Dictionary = family.parts.back()
	for candidate: Dictionary in family.parts:
		if family.parts.any(func(other): return other.stage == candidate.stage and other.code < candidate.code):
			part = candidate
			break
	var jump: Button = book._parts.find_child("Source%d"%part.code,true,false)
	var before: Dictionary = game.snapshot.duplicate(true)
	jump.grab_focus()
	await process_frame
	if not _check(_visible(jump),"источник виден после прокрутки"): return false
	_key(KEY_ENTER)
	if not _check(game.pending=="chapters","запрос только карты"): return false
	if not await _page("chapters"): return false
	var chapters = game.get_node("Chapters")
	if not _check(chapters.world.visible and not chapters.board.visible and chapters.world.stage==part.stage,
			"источник открывает карту без показа главы"): return false
	if not _tap(chapters.world.get_node("Go")): return false
	if not _check(chapters.selected==part.stage and chapters.labels.get_node("Drops").has_focus()
			and not chapters.modal.visible and not chapters._watching,"фокус на точном источнике"): return false
	var match_found := false
	for drop in chapters.view.entries[int(part.stage)-1].drops:
		if drop.get("item",{}).get("part",{}).get("code") == part.code:
			match_found = drop.repeat_pct==part.repeat_pct and drop.first_pct==part.first_pct
	# В ответе глав нет служебного идентификатора кампании из снаряжения.
	before.erase("campaign_id")
	return _check(match_found and game.snapshot==before and not chapters.view.receipt is Dictionary,
			"прогноз совпал, награды, траты и записи отсутствуют")


func _run() -> void:
	deadline = Time.get_ticks_msec()+60000
	if not await _import(): return
	game._send({"op":"gear"})
	if not await _page("gear"): return
	await _resize(1280,1.0)
	if not await _hero(): return
	for origin in ["gear","chapters"]:
		if not _check(game.page==origin,"начальная страница"): return
		for width in [740,1280]:
			for scale in [1.0,1.25]:
				await _resize(width,scale)
				if not await _return_to_entry(): return
		if not await _cancel_read(): return
		if not await _after_ack(): return
		if not await _visit(): return
	_key(KEY_ESCAPE)
	if not _check(game.get_node("Chapters").world.visible,"возврат к карте"): return
	_key(KEY_ESCAPE)
	if not await _page("home"): return
	print("Журнал · два входа, обновление, возврат, переход без боя")
	quit(0)
