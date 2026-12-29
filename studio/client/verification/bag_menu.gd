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


func _mark_width(popup: PopupMenu) -> int:
	# Проверяем и те варианты встроенной отметки, которые сами не выводим.
	# Стандартный значок в 16 px сдвигал конец текста прямо под галочку.
	var width := 0
	for key in ["checked","unchecked","indeterminate","radio_checked","radio_unchecked"]:
		for suffix in ["","_disabled"]:
			width = maxi(width,popup.get_theme_icon(key + suffix).get_width())
	return width


func _width(field: Button, popup: PopupMenu) -> bool:
	var points := popup.get_theme_font_size("font_size")
	var font := popup.get_theme_font("font")
	var longest := 0.0
	for i in popup.item_count:
		longest = maxf(longest,font.get_string_size(popup.get_item_text(i),0,-1,points).x)
	var left := popup.get_theme_constant("item_start_padding")
	var right := popup.get_theme_constant("item_end_padding")
	if field is OptionButton:
		left += _mark_width(popup) + popup.get_theme_constant("h_separation")
		var symbol := field in [bag._slot,bag._quality]
		if not _check(left >= (32 if symbol else 10) and right >= 22,
				"Подпись не должна заходить на знак и галочку"): return false
	var bars := popup.find_children("*","VScrollBar",true,false)
	if not _check(bars.size() == 1, "У списка должна быть одна полоса прокрутки"): return false
	var bar: VScrollBar = bars[0]
	var row := left + longest + right
	var panel := popup.get_theme_stylebox("panel").get_minimum_size().x
	var scale := popup.content_scale_factor
	var content := row + panel + (bar.size.x if bar.visible else 0.0)
	var wanted := maxf(field.get_global_rect().size.x,content * scale) + 2 * Menu.SHADOW * scale
	var width := mini(ceili(wanted),popup.max_size.x)
	var x := roundi(field.get_global_rect().position.x - Menu.SHADOW * scale)
	if not _check(popup.position.x == clampi(x,0,popup.max_size.x-popup.size.x),
			"Рамка должна начинаться у края кнопки, пока хватает места до края окна"): return false
	if not _check(absi(popup.size.x - width) <= 1,
			"Ширина списка с тенью должна определяться полем и строками · %s вместо %s" % [popup.size.x,width]):
		return false
	var canvas := popup.find_children("*","PopupMenuItems",true,false)
	if not _check(canvas.size() == 1, "полотно пунктов"): return false
	var items: Control = canvas[0]
	return _check(popup.size.x == popup.max_size.x or items.size.x + 1 >= row,
			"После прокрутки должно хватать места для полного названия и отметки")


func _resting(field: Button) -> bool:
	var arrow: Menu.Chevron = field.get_node("BagChevron")
	return arrow.arrow_angle == 0.0 and not arrow.is_processing()


# Все промежуточные состояния за один кадр, независимо от скорости машины.
func _rotation(field: OptionButton) -> bool:
	var arrow: Menu.Chevron = field.get_node("BagChevron")
	var popup := field.get_popup()
	var anchor := _physical(field)
	if not _check(_resting(field) and field.get_theme_icon("arrow") == Menu._spacer
			and Menu._spacer.get_size() == Vector2(12,8)
			and field.find_children("BagChevron","Node2D",false,false).size() == 1,
			"Один шеврон и прежняя ширина отступа"): return false
	field.grab_focus()
	_key(KEY_ENTER)
	var box := Rect2i(popup.position, popup.size)
	if not _check(popup.visible and arrow.is_processing() and arrow.arrow_angle == 0.0,
			"Список должен открываться до первого шага поворота"): return false
	arrow._process(0.07)
	if not _check(is_equal_approx(arrow.arrow_angle, PI * sin(PI/4))
			and _physical(field) == anchor and box == Rect2i(popup.position, popup.size),
			"За 70 мс шеврон проходит больше половины пути без сдвига поля и списка"): return false
	arrow._process(0.07)
	if not _check(is_equal_approx(arrow.arrow_angle, PI) and not arrow.is_processing()
			and _physical(field) == anchor and box == Rect2i(popup.position, popup.size),
			"Через 140 мс поворот должен остановиться без изменения размеров"): return false
	popup.hide()
	return _check(_resting(field), "Закрытие сразу возвращает шеврон вниз")


func _reopen(field: OptionButton) -> bool:
	var arrow: Menu.Chevron = field.get_node("BagChevron")
	var popup := field.get_popup()
	field.show_popup()
	arrow._process(0.03)
	popup.hide()
	if not _check(_resting(field), "Раннее закрытие отменяет поворот"): return false
	field.show_popup()
	if not _check(popup.visible and arrow.arrow_angle == 0.0 and arrow.is_processing(),
			"Повторное открытие начинает поворот заново"): return false
	arrow._process(0.04)
	field.hide()
	if not _check(_resting(field), "На скрытой кнопке движение должно остановиться"): return false
	popup.hide()
	field.show()
	return _check(_resting(field), "При возврате закрытое меню остаётся в покое")


func _reduced(field: OptionButton) -> bool:
	var arrow: Menu.Chevron = field.get_node("BagChevron")
	field.show_popup()
	arrow._process(0.03)
	Menu.set_reduced_motion(bag, true)
	if not _check(is_equal_approx(arrow.arrow_angle, PI) and not arrow.is_processing(),
			"Снижение движения завершает начатый поворот"): return false
	field.get_popup().hide()
	field.show_popup()
	if not _check(is_equal_approx(arrow.arrow_angle, PI) and not arrow.is_processing(),
			"Без движения шеврон поворачивается сразу при открытии"): return false
	field.get_popup().hide()
	for button in [bag.heroes,bag._links,bag._reserve] + bag._automatic._menus:
		if not _check(button.get_node("BagChevron").reduced_motion and _resting(button),
				"Настройка действует и у закрытых списков · " + str(button.name)): return false
	Menu.set_reduced_motion(bag, bag._reduced_motion)
	return _check(_resting(field), "После закрытия нет активной обработки")


func _open(field: OptionButton, keyboard := false) -> bool:
	var arrow: Menu.Chevron = field.get_node("BagChevron")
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
			and arrow.arrow_angle > 0 and popup.is_item_checked(field.selected)
			and panel.border_color == Menu.EDGE and panel.bg_color == Menu.INK
			and field.get_viewport_rect().grow(1).encloses(bounds) and scale * points >= 15.9,
			"раскрытое меню " + field.accessibility_name): return false
	if not _width(field,popup): return false
	var canvas := popup.find_children("*","PopupMenuItems",true,false)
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
			and field.selected == choice and _resting(field),
			"Esc закрывает только меню и сохраняет фокус")


func _pick(field: OptionButton, index: int) -> bool:
	if not await _open(field): return false
	var popup := field.get_popup()
	var items: Control = popup.find_children("*","PopupMenuItems",true,false)[0]
	var center := items.get_global_position() + Vector2(items.size.x / 2,(index+0.5)*Menu.HEIGHT)
	var pos := Vector2(popup.position) + center * popup.content_scale_factor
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
			and _resting(field), "щелчок по строке " + field.accessibility_name)


func _rules() -> bool:
	var canvas := root.content_scale_size
	if not _press_mouse(bag._rules_button): return false
	await _frames()
	var rules = bag._automatic
	if not _check(rules.visible and root.content_scale_size == canvas
			and _physical(rules).size.is_equal_approx(Vector2(root.size)),
			"авторазбор использует весь холст"): return false
	if not await _pick(rules._menus[0],2): return false
	if not await _cancel(rules._menus[1]) or not await _cancel(rules._menus[2]): return false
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


func _links() -> bool:
	var id: String = bag._selected
	var original: Dictionary = bag._rows[id]
	bag._rows[id] = original.duplicate(true)
	bag._rows[id].protected_by = ["Первый набор", "Второй набор"]
	bag._rows[id].protected_links = [{"item_id":id,"preset":"first"},{"item_id":id,"preset":"second"}]
	bag._inspect(id)
	if not _press_mouse(bag._links): return false
	await _frames()
	var popup: PopupMenu = bag._links.get_popup()
	if not _check(popup.visible and popup.item_count == 2 and bag._links.get_node("BagChevron").arrow_angle > 0,
			"Доступны обе ссылки на наборы и поворачивается шеврон"): return false
	if not _width(bag._links,popup): return false
	_key(KEY_ESCAPE)
	await _frames()
	bag._rows[id] = original
	bag._inspect(id)
	return _check(not popup.visible and _resting(bag._links) and game.page == "bag", "Ссылки закрываются без перехода к набору")


func _run() -> void:
	if not await _start(): return
	if not _press_mouse(game.get_node("Home")._entrances.store) or not await _page("bag"): return
	bag = game.get_node("Bag")
	Menu.set_reduced_motion(bag, false)
	if not _rotation(bag._quality) or not _reopen(bag._slot) or not _reduced(bag._sort): return
	await _frames()
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			root.size = Vector2i(width,720)
			root.content_scale_factor = zoom
			await _frames()
			if not _filters(): return
			for field in [bag._slot,bag._fresh,bag._sort,bag.heroes]:
				if not await _cancel(field): return
			if not await _pick(bag._quality,1): return
			if not _check(not bag._filtered.is_empty() and bag._filtered.all(func(r): return bag._rarity(r) == 1),
					"реальное применение фильтра редкости"): return
			if not await _open(bag._quality,true): return
			_key(KEY_UP)
			_key(KEY_ENTER)
			await _frames()
			if not _check(bag._quality.selected == 0, "смена фильтра клавиатурой"): return
			if not await _links(): return
			if not await _rules(): return
			if not _press_mouse(bag._extras): return
			await _frames()
			if not await _cancel(bag._reserve) or not await _pick(bag._reserve,2): return
			if not _check(bag._reserve.get_selected_id()==2, "запас по исходному номеру"): return
			_key(KEY_ESCAPE)
			await _frames()
			print("GL_BAG_MENU ",width," ",zoom)
	if not await _long_source(): return
	print("GL_BAG_MENU_OK")
	quit(0)
