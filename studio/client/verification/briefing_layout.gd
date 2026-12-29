extends "res://verification/collection_levels.gd"

var yard: Control
var card: Control


func _tooltip(value: String) -> bool:
	for popup in root.get_embedded_subwindows():
		if not popup.visible or not popup is PopupPanel: continue
		for label: Label in popup.find_children("*", "Label", true, false):
			if label.text == value: return true
	return false


func _hover(source: Button, point: Vector2, early: bool) -> bool:
	_move(Vector2.ONE)
	await process_frame
	_move(point)
	await create_timer(0.1 if early else 0.9).timeout
	var tip := source.tooltip_text
	if not _check(root.gui_get_hovered_control() == source and not tip.is_empty() and _tooltip(tip) != early,
			"Наведение до F2 · %s · %s" % [point,early]): return false
	_key(KEY_F2)
	for i in 3: await process_frame
	if not _check(card.back.has_focus() and not _tooltip(tip), "F2 должен сразу закрыть подсказку двора"): return false
	await create_timer(0.9).timeout
	if not _check(not _tooltip(tip), "Отложенная подсказка двора не должна появиться в карточке"): return false
	var revision: String = game.snapshot.revision
	for i in 5:
		if card.rename_founder.has_focus(): break
		_key(KEY_TAB)
		if not _check(card.is_ancestor_of(root.gui_get_focus_owner()), "Tab остаётся в карточке"): return false
	if not _check(card.rename_founder.has_focus(), "Выбор смены имени"): return false
	_key(KEY_ENTER)
	if not await _page("home"): return false
	if not _check(game._rename != null and game._rename.field.has_focus() and not _tooltip(tip),
			"Ввод имени без прежней подсказки"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	if not _check(card.rename_founder.has_focus() and not _tooltip(tip) and revision == game.snapshot.revision,
			"Отмена возвращает в карточку без изменений"): return false
	_key(KEY_ESCAPE)
	var back: Button = yard._details if yard._sheet.visible else yard._about
	return _check(back.has_focus() and not card.visible, "Возврат к герою во дворе")


func _fit(width: int, zoom: float) -> bool:
	await _resize(width, zoom)
	var boxes: Array[Rect2] = []
	var minimum := 100.0
	for control: Control in card.get_children():
		if not control.visible or control == card._panel: continue
		var rect := _bounds(control)
		if not _check(_bounds(card).grow(1).encloses(rect), "За границей карточки · %s" % rect): return false
		for box in boxes:
			if not _check(not box.intersects(rect), "Пересечение · %s и %s" % [box, rect]): return false
		boxes.append(rect)
		if control is Button and not _check(rect.size.x >= 40 and rect.size.y >= 40, "Малая кнопка · %s" % rect): return false
		if not (control is Label or control is Button or control is RichTextLabel): continue
		var rich := control is RichTextLabel
		if not rich and control.text.is_empty(): continue
		var px := control.get_theme_font_size("normal_font_size" if rich else "font_size")
		var actual := px * (root.get_final_transform() * control.get_global_transform()).get_scale().y
		minimum = minf(minimum,actual)
		if not _check(actual >= 16, "Мелкий текст · %s · %s" % [control.name,actual]): return false
		if rich:
			if not _check(control.get_content_width() <= control.size.x + 1, "Ширина описания"): return false
		elif control is Label and control.autowrap_mode != TextServer.AUTOWRAP_OFF:
			if not _check(control.get_visible_line_count() >= control.get_line_count(), "Подсказка целиком"): return false
		else:
			var room := control.size
			if control is Button: room -= control.get_theme_stylebox("normal").get_minimum_size()
			var text := control.get_theme_font("font").get_multiline_string_size(control.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px)
			if not _check(text.x <= room.x + 1 and text.y <= room.y + 1,
					"Размер надписи %s при доступных %s · %s" % [text,room,control.name]): return false
	print("GL_BRIEF_FIT ",width," ",zoom," min=",minimum," back=",_bounds(card.back).size," body=",_bounds(card.body).size)
	return true


func _read() -> bool:
	_key(KEY_F2)
	_key(KEY_TAB)
	var hero: String = game.snapshot.hero_id
	for width in [740, 1280, 1710, 740]:
		for zoom in [1.0,1.25]:
			if not await _fit(width,zoom): return false
			if not _check(card.body.has_focus() and card._hero_id == hero and card.body.get_parsed_text().contains(game.snapshot.briefing.title),
					"Описание выбранного героя остаётся в фокусе"): return false
			var bar: VScrollBar = card.body.get_v_scroll_bar()
			for i in 12: _key(KEY_PAGEDOWN)
			if not _check(bar.value + bar.page >= bar.max_value - 1, "Конец описания доступен"): return false
			for i in 12: _key(KEY_PAGEUP)
			if not _check(bar.value == 0, "Возврат к цели"): return false
	_key(KEY_ESCAPE)
	return _check(yard._about.has_focus(), "Возврат во двор")


func _choices() -> bool:
	# Два длинных действия проверяем отдельно от доступности маршрутов в кампании.
	var data: Dictionary = game.snapshot.duplicate(true)
	var person: Dictionary = yard.heroes.current.duplicate(true)
	data.briefing = {"stage":"complete", "title":"Цель", "text":"Проверка двух действий. ".repeat(20),
		"lesson":{"training":true,"watch":false,"infirmary":false,"action_ids":["watch","infirmary"]}}
	card.open(person.name,person,data.briefing,true,data)
	if not _check(card.other.visible, "Две кнопки цели"): return false
	for width in [740,1280]:
		if not await _fit(width,1.25): return false
	_key(KEY_ESCAPE)
	return _check(yard._about.has_focus(), "Выход без выбора действия")


func _run() -> void:
	deadline = Time.get_ticks_msec() + 60000
	root.size = Vector2i(1280,720)
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/") and AudioServer.get_driver_name() == "Dummy"
			and OS.get_cmdline_user_args() == PackedStringArray([home.path_join("gl-studio-brief")]),
			"Нужен изолированный профиль"): return
	if FileAccess.file_exists(home.path_join("ready.glstudio")):
		if not await _import(): return
		gear = game.get_node("Gear")
		game._send({"op":"bag"})
		if not await _page("bag"): return
		var fourth := _row_at(3)
		if not fourth.is_empty():
			var bag = game.get_node("Bag")
			bag._inspect(fourth.id)
			if not _tap(bag._gear) or not await _page("gear"): return
			if not _check(gear.selected_item_id() == fourth.id, "Четвёртая часть в сравнении"): return
			if not _tap(gear._equip) or not await _page("gear"): return
			if not _check(gear._worn_id == fourth.id and gear._latest.collection.bonus == fourth.collection_change.after.bonus,
					"Четыре части на герое"): return
			_key(KEY_ESCAPE)
			if not await _page("bag"): return
			print("GL_BRIEF_FOUR_OK")
		_key(KEY_ESCAPE)
		if not await _page("home"): return
	elif not await _start(): return
	yard = game.get_node("Home")
	card = yard._briefing
	for width in [740,1280]:
		for zoom in [1.0,1.25]:
			await _resize(width,zoom)
			var point := _bounds(yard._about).get_center()
			if not await _hover(yard._about,point,false): return
			if zoom == 1.25 and not await _hover(yard._about,point,true): return
			if not _tap(yard._menu): return
			await process_frame
			if not await _hover(yard.heroes,_bounds(yard.heroes).get_center(),zoom == 1.0): return
			_key(KEY_ESCAPE)
	if not await _read() or not await _choices(): return
	print("GL_BRIEFING_LAYOUT_OK")
	quit()
