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
		var action: Button = line.get_node("Action")
		if action.visible:
			if not _check(_bounds(line).grow(1).encloses(_bounds(action)) and _bounds(action).size.x >= 40,
					"Действие внутри подсвеченной строки"): return false
		elif not _check(_bounds(line).is_equal_approx(_bounds(button)), "Доступ к подсказке до правого края"): return false
		if not _fits(button): return false
	var plate: StyleBoxFlat = inspect.get_parent().get_theme_stylebox("panel")
	if not _check(plate.border_width_right >= 2 and plate.corner_radius_top_left > plate.corner_radius_top_right
			and plate.corner_radius_bottom_right > plate.corner_radius_bottom_left,
			"Рамка фокуса должна охватывать всю строку"): return false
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
	# Высокий холст вмещает обычное описание целиком. Временная длинная
	# подпись источника нужна только для проверки PageDown и позиции.
	var row: Dictionary = bag._rows[item]
	bag._rows[item] = row.duplicate(true)
	var source: Dictionary = bag._rows[item].get("part", bag._rows[item])
	var field := "name" if row.has("part") else "source"
	source[field] = source.get(field, "") + "\nПроверка прокрутки".repeat(26)
	bag._inspect(item)
	await _frames()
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
	bag._rows[item] = row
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


func _long_title() -> bool:
	var original: Dictionary = bag._rows[item]
	var name := "Длинное название для проверки переноса строки"
	bag._rows[item] = original.merged({"name":name}, true)
	bag._refresh()
	for width in [1280,740]:
		await _resize(width,1.25)
		var selected: Button
		for line in bag._list.get_children():
			var button: Button = line.get_node("Inspect")
			if button.get_meta("item") == item: selected = button
		if not _check(is_instance_valid(selected) and name in selected.tooltip_text and name in selected.accessibility_name
				and name in selected.get_node("Title").text, "Длинное имя, подсказка и доступное название"): return false
		if not _fits(selected): return false
	bag._rows[item] = original
	bag._refresh()
	await _frames()
	return true


func _automatic() -> bool:
	var canvas: Vector2i = root.content_scale_size
	if not _tap(bag._rules_button): return false
	await _frames()
	if not _check(bag._automatic.visible and root.content_scale_size == canvas,
			"Авторазбор сохраняет холст сумки"): return false
	var rules = bag._automatic
	if not _tap(rules._trial) or not await _page("bag"): return false
	await _frames()
	if not _check(rules._confirm.visible and rules._next.visible and rules._scroll.focus_mode == Control.FOCUS_ALL,
			"Несколько страниц пробы и прокрутка до подтверждения"): return false
	rules._scroll.grab_focus()
	_key(KEY_END)
	await _frames()
	var bar: VScrollBar = rules._scroll.get_v_scroll_bar()
	if not _check(bar.value > 0 and bar.value + bar.page >= bar.max_value - 1
			and _visible(rules._confirm) and rules._notice.is_visible_in_tree()
			and _bounds(rules).encloses(_bounds(rules._notice)),
			"Конец страницы авторазбора с клавиатуры не скрывает предупреждение и действие"): return false
	_key(KEY_ESCAPE)
	if not await _page("bag"): return false
	if not _check(rules.visible and not rules._confirm.visible, "Отмена пробы возвращает к правилам"): return false
	_key(KEY_ESCAPE)
	await _frames()
	return _check(bag._stage.visible and bag._rules_button.has_focus() and bag._selected == item
			and root.content_scale_size == Vector2i(740,720), "После авторазбора восстанавливаются сумка и фокус")


func _surplus_controls() -> bool:
	if not _check(bag._extras.visible and not bag._reserve.visible and not bag._filtered_surplus.visible,
			"Запас копий скрыт до запроса излишков"): return false
	if not _tap(bag._extras): return false
	await _frames()
	for width in [1280,740]:
		for zoom in [1.0,1.25]:
			await _resize(width, zoom)
			if not _positions(): return false
			if not _check(_visible(bag._surplus) and _visible(bag._filtered_surplus) and _visible(bag._reserve)
					and bag._selected == item, "Обе границы излишков и прежний номер вещи"): return false
	_key(KEY_TAB)
	if not _check(bag._reserve.has_focus(), "Tab к запасу одинаковых вещей"): return false
	_key(KEY_ESCAPE)
	await _frames()
	return _check(game.page == "bag" and bag._extras.has_focus() and not bag._reserve.visible
			and bag._selected == item, "Esc сворачивает излишки без выхода из сумки")


func _quick_preview() -> bool:
	var target: Button
	for line in bag._list.get_children():
		var inspect_row: Button = line.get_node("Inspect")
		if inspect_row.get_meta("item") == item:
			inspect_row.grab_focus()
			target = line.get_child(1)
	await _frames()
	for line in bag._list.get_children():
		var action: Button = line.get_child(1)
		if not _check(action.visible == (target == action), "Разбор только у выбранной вещи"): return false
	if not _check(target.tooltip_text.contains("№" + item) and target.accessibility_name.contains("Разобрать")
			and _bounds(bag._scroll).grow(1).encloses(_bounds(target)), "Подсказка и цель разбора одного экземпляра"): return false
	if not _tap(target) or not await _page("bag"): return false
	await _frames()
	if not _check(bag._offer.get("ids") == [item] and bag._back.has_focus(),
			"Проверка одной вещи начинается с отмены") or not _positions(): return false
	_key(KEY_ESCAPE)
	if not await _page("bag"): return false
	return _check(bag._offer.is_empty() and bag._selected == item and bag._rows.has(item),
			"Отмена оставляет выбранный экземпляр в сумке")


func _forge_picker() -> bool:
	var forge = game.get_node("Forge")
	await _resize(1280, 1.0)
	if not _tap(bag._forge) or not await _page("forge"): return false
	if not _check(forge._view.id == item, "Кузница открывает выбранную вещь"): return false
	if not _tap(forge.get_node("Pick")) or not await _page("bag"): return false
	await _resize(740, 1.25)
	if not _positions() or not _check(bag.picking_for_forge() and not bag._mode.visible and not bag._extras.visible
			and bag._selected == item, "Выбор из кузницы без разбора"): return false
	bag._search.grab_focus()
	for pressed in [true,false]:
		var key := InputEventKey.new()
		key.keycode = KEY_0
		key.unicode = 48
		key.pressed = pressed
		root.push_input(key,true)
	await _frames()
	if not _check(bag._filtered.is_empty() and bag._forge.disabled and bag._search.has_focus()
			and "Нет вещей" in bag._details.get_parsed_text(), "Пустой поиск оставляет фокус и объяснение"): return false
	_key(KEY_ESCAPE)
	if not await _page("forge"): return false
	if not _check(forge._view.id == item and bag._search.text.is_empty(), "Esc восстанавливает заказ и поиск"): return false
	await _resize(1280, 1.0)
	_key(KEY_ESCAPE)
	if not await _page("bag"): return false
	return _check(not bag.picking_for_forge() and bag._selected == item
			and root.gui_get_focus_owner().get_meta("item","") == item, "Возврат к выбранной строке из кузницы")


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
	if not await _popup() or not await _compare(): return
	if not await _long_title() or not await _automatic(): return
	if not await _surplus_controls() or not await _quick_preview() or not await _forge_picker(): return
	await _resize(740,1.25)
	if not await _modes(): return
	_key(KEY_ESCAPE)
	if not await _page("home"): return
	print("GL_BAG_LAYOUT_OK")
	quit()
