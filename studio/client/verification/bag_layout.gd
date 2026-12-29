extends "res://verification/collection_live.gd"

var bag: Control
var inspect: Button
var item: String
var person: String


func _frames() -> void:
	for i in 5: await process_frame


func _points(node: Control) -> float:
	var key := "normal_font_size" if node is RichTextLabel else "font_size"
	return node.get_theme_font_size(key) * (root.get_final_transform() * node.get_global_transform()).get_scale().y


func _positions() -> bool:
	var frame := _bounds(bag._stage)
	var boxes: Array[Control] = []
	for control: Control in bag._stage.get_children() + bag._filters.get_children() + bag._panel.get_children():
		if not control.is_visible_in_tree() or control == bag._filters or control == bag._panel: continue
		var rect := _bounds(control)
		if not _check(frame.grow(1).encloses(rect), "За границей склада · %s %s" % [control.name,rect]): return false
		if control is BaseButton or control is LineEdit:
			if not _check(rect.size.y >= 39.9, "Малая высота действия · " + str(control.name)): return false
		for other in boxes:
			if not _check(not rect.intersects(_bounds(other)), "Пересечение · %s и %s" % [control.name,other.name]): return false
		boxes.append(control)
	return true


func _readable(width: int, zoom: float) -> bool:
	await _resize(width, zoom)
	if not _positions(): return false
	if not _check(bag._selected == item and bag.heroes.current.id == person
			and inspect.has_focus() and _bounds(bag._scroll).grow(1).encloses(_bounds(inspect)),
			"После смены размера должна остаться видна та же вещь в фокусе"): return false
	var minimum := 17.9 if width == 740 and zoom == 1.25 else 15.9
	for node: Control in [bag.heroes, inspect.get_node("Title"), inspect.get_node("Stat"),
			inspect.get_node("Caption"), bag._details, bag._gear]:
		if not _check(_points(node) >= minimum, "Кегль %s · %s" % [node.name,_points(node)]): return false
	for line in bag._list.get_children():
		var button: Button = line.get_node("Inspect")
		if not _check(_bounds(button).size.y >= 39.9 and not _bounds(button).intersects(_bounds(line.get_child(1))),
				"Высота строки и доступ к действию"): return false
		if not _fits(button): return false
	if width == 740 and not _check(bag._details.get_parsed_text().contains(bag._estimate.text),
			"Пояснение к заточке доступно в свойствах"): return false
	print("GL_BAG_FIT ", width, " ", zoom, " ", _points(bag.heroes), " ", _points(inspect.get_node("Stat")),
			" ", _points(bag._gear), " ", _bounds(inspect).size, " ", _bounds(bag.heroes).size)
	return true


func _popup() -> bool:
	if not _tap(bag.heroes): return false
	await _frames()
	var popup: PopupMenu = bag.heroes.get_popup()
	var pixel := (root.get_final_transform() * popup.get_final_transform()).get_scale().y
	var font := popup.get_theme_font_size("font_size")
	var height := popup.get_theme_font("font").get_height(font) + popup.get_theme_constant("v_separation")
	if not _check(popup.visible and pixel * font >= 15.9 and pixel * height >= 40, "Размер пункта выбора героя"): return false
	_key(KEY_ESCAPE)
	await _frames()
	if not _check(not popup.visible and game.page == "bag" and bag._selected == item, "Esc только из списка"): return false
	inspect.grab_focus()
	await _frames()
	return true


func _compare() -> bool:
	_key(KEY_RIGHT)
	if not bag._details.has_focus(): _key(KEY_RIGHT)
	if not _check(bag._details.has_focus(), "Стрелка к свойствам"): return false
	for i in 5: _key(KEY_PAGEDOWN)
	await _frames()
	var bar: VScrollBar = bag._details.get_v_scroll_bar()
	var y: float = bar.value
	var list_y: int = bag._scroll.scroll_vertical
	if not _check(y > 0 and y + bar.page >= bar.max_value - 1 and list_y > 0, "Доступ до конца свойств"): return false
	await _resize(1280,1.0)
	await _resize(740,1.25)
	if not _check(bag._details.has_focus() and is_equal_approx(bar.value,y) and bag._scroll.scroll_vertical == list_y,
			"После перестройки сохраняются прокрутка списка и свойств"): return false
	_key(KEY_TAB)
	if not _check(bag._gear.has_focus(), "Tab к сравнению"): return false
	_key(KEY_ENTER)
	if not await _page("gear"): return false
	if not _check(game.get_node("Gear").selected_item_id() == item, "Сравнение выбранного номера"): return false
	_key(KEY_ESCAPE)
	if not await _page("bag"): return false
	await _frames()
	return _check(bag._selected == item and bag.heroes.current.id == person and bag._scroll.scroll_vertical == list_y
			and root.gui_get_focus_owner().get_meta("item","") == item, "Esc возвращает строку, героя и позицию")


func _modes() -> bool:
	if not _tap(bag._mode): return false
	await _frames()
	if not _check(bag._batch and bag._all.visible and bag._clear.visible, "Команды отметок") or not _positions(): return false
	if not _tap(bag._all): return false
	await _frames()
	if not _tap(bag._review) or not await _page("bag"): return false
	await _frames()
	if not _check(not bag._offer.is_empty() and bag._back.has_focus(), "Проверка начинается с отмены") or not _positions(): return false
	_key(KEY_ESCAPE)
	if not await _page("bag"): return false
	return _check(bag._offer.is_empty() and bag._batch and bag._selected == item,
			"Отмена проверки возвращает отметки и выбранную вещь")


func _run() -> void:
	root.size = Vector2i(1280,720)
	if not await _import(): return
	game._send({"op":"bag"})
	if not await _page("bag"): return
	bag = game.get_node("Bag")
	person = bag.heroes.current.id
	await _resize(740,1.25)
	inspect = bag._list.get_child(4).get_node("Inspect")
	item = inspect.get_meta("item")
	for i in 4: _key(KEY_DOWN)
	await _frames()
	for width in [740, 1280, 1710, 740]:
		for zoom in [1.0,1.25]:
			if not await _readable(width, zoom): return
	if not await _popup() or not await _compare() or not await _modes(): return
	_key(KEY_ESCAPE)
	if not await _page("home"): return
	print("GL_BAG_LAYOUT_OK")
	quit()
