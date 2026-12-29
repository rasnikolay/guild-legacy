extends "res://verification/bag_scale.gd"

# Тот же изолированный вход, что у bag_scale. Проверяем настоящие события
# встроенного PopupMenu, не подменяя выбор вызовом item_selected.
const Menu := preload("res://r02/bag/menu.gd")
var bag: Control


func _frames() -> void:
	for i in 3: await process_frame


func _room(field: OptionButton) -> float:
	var frame := field.get_theme_stylebox("normal")
	return field.size.x - frame.get_minimum_size().x - field.get_theme_icon("arrow").get_width() \
		- field.get_theme_constant("h_separation")


func _filters() -> bool:
	var edge := Rect2(Vector2.ZERO, Vector2(root.size)).grow(0.1)
	var last := _physical(bag._search).end.x
	for field: OptionButton in [bag._slot, bag._quality, bag._fresh, bag._sort]:
		var rect := _physical(field)
		if not _check(edge.encloses(rect) and rect.position.x >= last + 5.9 and rect.size.y >= 40
				and field.get_theme_constant("arrow_margin") >= 10 and not field.accessibility_name.is_empty(),
				"поля фильтров и правый отступ"): return false
		last = rect.end.x
		for i in field.item_count:
			var font := field.get_theme_font("font")
			var width := font.get_string_size(field.get_item_text(i),0,-1,field.get_theme_font_size("font_size")).x
			if not _check(width <= _room(field), "место для подписи " + field.accessibility_name + " " + str(i)): return false
	return true


func _open(field: OptionButton, keyboard := false) -> bool:
	var closed := field.get_theme_icon("arrow")
	if keyboard:
		field.grab_focus()
		_key(KEY_ENTER)
	elif not _press_mouse(field): return false
	await _frames()
	var popup := field.get_popup()
	var bounds := Rect2(Vector2(popup.position),Vector2(popup.size))
	var scale := (root.get_final_transform() * popup.get_final_transform()).get_scale().y
	var points := popup.get_theme_font_size("font_size")
	var panel: StyleBoxFlat = popup.get_theme_stylebox("panel")
	if not _check(popup.visible and not popup.is_native_menu() and popup.is_embedded()
			and field.get_theme_icon("arrow") != closed and popup.is_item_checked(field.selected)
			and panel.border_color == Menu.EDGE and panel.bg_color == Menu.INK
			and field.get_viewport_rect().grow(1).encloses(bounds) and scale * points >= 15.9,
			"раскрытое меню " + field.accessibility_name): return false
	var canvas := popup.find_children("*","PopupMenuItems",true,false)
	if not _check(canvas.size() == 1, "полотно пунктов"): return false
	var marks: Control = canvas[0].get_child(1)
	return _check(marks is Menu.Marks and marks.highlight.visible
			and marks.highlight.position.y == field.selected * Menu.HEIGHT
			and is_equal_approx(canvas[0].size.y,field.item_count * float(Menu.HEIGHT)),
			"выделение без сдвига индексов " + field.accessibility_name)


func _cancel(field: OptionButton) -> bool:
	var choice := field.selected
	if not await _open(field,true): return false
	_key(KEY_DOWN)
	_key(KEY_ESCAPE)
	await _frames()
	return _check(not field.get_popup().visible and field.has_focus() and game.page == "bag"
			and field.selected == choice and field.get_theme_icon("arrow") == Menu._down,
			"Esc закрывает только меню и сохраняет фокус")


func _pick(field: OptionButton, index: int) -> bool:
	if not await _open(field): return false
	var popup := field.get_popup()
	var pos := Vector2(popup.position) + Vector2(70, 12 + (index+0.5)*Menu.HEIGHT) * popup.content_scale_factor
	var point := root.get_final_transform() * pos
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = point
		event.global_position = point
		root.push_input(event,false)
	await _frames()
	return _check(not popup.visible and field.selected == index and popup.is_item_checked(index)
			and field.get_theme_icon("arrow") == Menu._down, "щелчок по строке " + field.accessibility_name)


func _rules() -> bool:
	var canvas := root.content_scale_size
	if not _press_mouse(bag._rules_button): return false
	await _frames()
	var rules = bag._automatic
	if not _check(rules.visible and root.content_scale_size == canvas
			and _physical(rules).size.is_equal_approx(Vector2(root.size)),
			"авторазбор использует весь холст"): return false
	if not await _pick(rules._menus[0],2) or not await _cancel(rules._menus[2]): return false
	var field: OptionButton = rules._menus[0]
	var text := field.get_theme_font("font").get_multiline_string_size(
			field.text,0,_room(field),field.get_theme_font_size("font_size"))
	if not _check(text.y <= field.size.y and rules._menus[2].selected == 0,
			"длинная подпись правила и независимость редкостей"): return false
	if root.size.x == 740 and root.content_scale_factor == 1.25:
		for width in [1280,740]:
			root.size = Vector2i(width,720)
			await _frames()
			if not _check(rules._menus[2].has_focus() and field.selected == 2
					and _physical(rules).size.is_equal_approx(Vector2(root.size)),
					"изменение ширины сохраняет поле в фокусе и выбранное правило"): return false
	if not _press_mouse(rules._trial) or not await _page("bag"): return false
	await _frames()
	if not _check(rules._confirm.visible and rules._back.has_focus()
			and not rules._notice.text.is_empty() and rules._list.get_child_count() > 0,
			"предпросмотр с предупреждением до подтверждения"): return false
	for label: Label in [rules._hint,rules._heading,rules._notice]:
		if not _check(label.get_line_count() <= label.get_visible_line_count()
				and not _physical(label).intersects(_physical(rules._scroll)), "пояснения видны над списком"): return false
	_key(KEY_ESCAPE)
	if not await _page("bag"): return false
	if not _check(rules.visible and field.selected == 2 and not rules._confirm.visible,
			"отмена оставляет черновик"): return false
	_key(KEY_ESCAPE)
	await _frames()
	return _check(bag._rules_button.has_focus() and bag._stage.visible, "возврат из авторазбора")


func _long_source() -> bool:
	root.size = Vector2i(740,720)
	root.content_scale_factor = 1.25
	await _frames()
	var field: OptionButton = bag._fresh
	var index := field.item_count
	var bounds := _physical(field)
	var full := "Длинное название источника ".repeat(5) + "№123"
	bag._sources = [{"caption":full}]
	bag._build_sources()
	field.select(index)
	await _frames()
	if not _check(field.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
			and field.text == full and field.get_popup().get_item_tooltip(index) == full
			and _physical(field).is_equal_approx(bounds), "полное название серии доступно без расширения поля"): return false
	return await _cancel(field)


func _run() -> void:
	if not await _start(): return
	if not _press_mouse(game.get_node("Home")._entrances.store) or not await _page("bag"): return
	bag = game.get_node("Bag")
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			root.size = Vector2i(width,720)
			root.content_scale_factor = zoom
			await _frames()
			if not _filters() or not await _cancel(bag._slot): return
			if not await _pick(bag._quality,1): return
			if not _check(not bag._filtered.is_empty() and bag._filtered.all(func(r): return bag._rarity(r) == 1),
					"реальное применение фильтра редкости"): return
			if not await _open(bag._quality,true): return
			_key(KEY_UP)
			_key(KEY_ENTER)
			await _frames()
			if not _check(bag._quality.selected == 0, "смена фильтра клавиатурой"): return
			if not await _rules(): return
			print("GL_BAG_MENU ",width," ",zoom)
	if not await _cancel(bag.heroes) or not await _cancel(bag._sort): return
	if not _press_mouse(bag._extras): return
	await _frames()
	if not await _cancel(bag._reserve) or not await _pick(bag._reserve,2): return
	if not _check(bag._reserve.get_selected_id()==2, "запас по исходному номеру"): return
	_key(KEY_ESCAPE)
	await _frames()
	if not await _long_source(): return
	print("GL_BAG_MENU_OK")
	quit(0)
