extends "res://verification/chapter_loot.gd"

# Физические размеры, включая поля keep. Сценарий работает только на
# изолированном профиле из desktop_entry.gd и через обычные команды.
func _pixels(control: Control, base := 0) -> float:
	var px := base if base > 0 else control.get_theme_font_size("font_size")
	return px * _bounds(control).size.x / control.size.x


func _scales(button: Button, controls: Array) -> bool:
	if not await super._scales(button,controls): return false
	if not gear._review.is_visible_in_tree(): return true
	var review = gear._review
	for width in [1280,740]:
		var initial := []
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			var rect := _bounds(review)
			var labels: Array = review._labels.get_children()
			var sizes := [_pixels(labels[0]),_pixels(labels[1]),_pixels(labels[2]),_pixels(labels[3]),_pixels(button)]
			print("REVIEW ",width," ",zoom," ",rect," px ",sizes)
			if not _check(rect.size.y >= 680 and Rect2(0,0,width,720).grow(1).encloses(rect)
					and Rect2(Vector2.ZERO,review.size).encloses(review.frame()),"единая рамка в границах окна"): return false
			if not _check(button.has_focus() and not gear._hold.visible and gear._retry.visible,
					"фокус и действия после смены ширины"): return false
			if zoom == 1.0: initial = sizes
			for i in sizes.size():
				if not _check(sizes[i] >= initial[i] * (1.1 if zoom > 1 else 0.99),"увеличение подписи "+str(i)): return false
			for label: Label in labels:
				if not _check(review.frame().grow(1).encloses(label.get_rect())
						and label.get_visible_line_count() == label.get_line_count(),"сравнение без обрезки "+str(label.position)): return false
	return true


func _preview_fit() -> bool:
	var original: Dictionary = game.snapshot.equipment.duplicate(true)
	if not _tap(gear._fit_menu) or not _tap(gear._fit) or not await _page("gear"): return false
	var count: int = gear._offer.get("rows",[]).size()
	if not _check(gear._choice.visible and game.snapshot.equipment == original,
			"предпросмотр без замены"): return false
	_key(KEY_ESCAPE)
	if not await _page("gear") or not _check(not gear._choice.visible
			and game.snapshot.equipment == original,"отмена без замены"): return false
	if count == 0: return true
	if not _tap(gear._fit_menu) or not _tap(gear._fit) or not await _page("gear"): return false
	if not _tap(gear._choice.buttons.back()) or not await _page("gear"): return false
	if not _check(not gear._board.result.is_empty() and not gear._undo.disabled,"отмена доступна после подтверждения"): return false
	if not _tap(gear._undo) or not await _page("gear"): return false
	return _check(gear._undo.disabled and game.snapshot.equipment == original,"отмена должна вернуть исходную экипировку")


func _storage() -> bool:
	_key(KEY_ESCAPE)
	if not _check(screen.world.is_visible_in_tree() and not screen.board.visible and game.pending == "",
			"Первый Esc должен вернуть с этапа на карту мира"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	var bag = game.get_node("Bag")
	if not _tap(game.get_node("Home")._entrances.store) or not await _page("bag"): return false
	var ids: Array = bag._rows.keys().filter(func(id): return bag._rows[id].get("can_gear",false))
	if not _check(not ids.is_empty(),"доступна вещь из сумки"): return false
	var id: String = ids.back()
	bag._search.text = "№"+id
	bag._filter(bag._search.text)
	if not _tap(bag._gear) or not await _page("gear"): return false
	if not _check(gear.selected_item_id() == id and gear._data.size() == 16,"вход по номеру, все места"): return false
	for width in [1280,740]:
		var initial := []
		for zoom in [1.0,1.1,1.25]:
			await _resize(width,zoom)
			var box := _bounds(gear._board)
			var sizes := [_pixels(gear._board,gear._board.points(16)),_pixels(gear._board,gear._board.points(17)),
				_pixels(gear._equip),_pixels(gear._fit_menu)]
			print("STOCK ",width," ",zoom," ",box," px ",sizes)
			if zoom == 1.0: initial = sizes
			for i in sizes.size():
				if not _check(sizes[i] >= initial[i] * (1.1 if zoom == 1.25 else 0.99),"увеличение в сумке "+str(i)): return false
			if not _check(box.size.y >= 675 and Rect2(0,0,width,720).grow(1).encloses(box),"сумка в границах окна"): return false
			if not _tap(gear._fit_menu): return false
			for b in gear._slots + [gear._fit_menu,gear._goal,gear._fit,gear._others,gear._more,gear._undo]:
				if not _check(box.grow(1).encloses(_bounds(b)), "действие должно оставаться в поле зрения"): return false
			_key(KEY_ESCAPE)
	if not _tap(gear._more): return false
	_key(KEY_ESCAPE)
	if not _check(gear._more.has_focus(),"возврат из подробностей"): return false
	if not await _preview_fit(): return false
	_key(KEY_ESCAPE)
	if not await _page("bag"): return false
	var focus := root.gui_get_focus_owner()
	return _check(bag._selected == id and bag._search.text == "№"+id and focus != null
			and focus.get_meta("item","") == id,"должны сохраниться фильтр, номер и фокус")


func _run() -> void:
	if not await _start(): return
	await _resize(1280,1.0)
	if not await _prepare(): return
	screen = game.get_node("Chapters")
	gear = game.get_node("Gear")
	if not await _threshold() or not await _first() or not await _storage(): return
	print("WARDROBE_ENTRY_OK")
	quit(0)
