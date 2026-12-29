extends "res://verification/desktop_click.gd"

var menu
var help
var signals_seen := []


func _bounds(node: Control) -> Rect2:
	return root.get_final_transform() * node.get_global_rect()


func _button(button: Button) -> bool:
	var box := _bounds(button)
	var pixels := box.size.y/button.size.y
	return _check(button.is_visible_in_tree() and not button.disabled and box.size.y>=40
			and (button.text.is_empty() or button.get_theme_font_size("font_size")*pixels>=15.99)
			and button.get_combined_minimum_size().x<=button.size.x
			and Rect2(Vector2.ZERO,root.size).encloses(box.grow(3)),"кнопка и фокус · "+button.text)


func _layout() -> bool:
	var area := _bounds(menu._panel)
	var list := _bounds(help)
	var bar: VScrollBar = help.get_v_scroll_bar()
	if not _check(Rect2(Vector2.ZERO,root.size).encloses(area) and area.encloses(list)
			and area.encloses(_bounds(help.search)) and not _bounds(help.search).intersects(_bounds(menu._title))
			and _button(menu._back) and menu._controls.has_focus() and bar.visible
			and bar.page>0 and bar.page<bar.max_value and _bounds(bar).size.x>=39.99
			and not help.get_h_scroll_bar().visible,"экран и полоса прокрутки"): return false
	var text := PackedStringArray()
	for node in help.find_children("*","Control",true,false):
		if not _check(not (node is LineEdit or node is TextEdit or node is Slider or node is BaseButton),
				"строки только для чтения"): return false
		if not node is Label or not node.is_visible_in_tree(): continue
		var label := node as Label
		text.append(label.text)
		var bounds := _bounds(label)
		var px := label.get_theme_font_size("font_size")
		if not _check(px*bounds.size.y/label.size.y>=15.99 and label.get_line_count()<=label.get_visible_line_count(),
				"читаемость · %s · %s"%[label.text,bounds]): return false
		if label.text in ["Инвентарь и склад","Карта мира · Главы и земли","Характеристики и Школы"]:
			if not _check(list.encloses(bounds), "быстрые переходы видны сразу · "+label.text): return false
		if not _check(bounds.position.x>=list.position.x-1 and bounds.end.x<=_bounds(bar).position.x+1,
				"строка внутри столбца · "+label.text): return false
	var copy := "\n".join(text)
	for key in ["I / Ш","M / Ь","P / З","Двор","F2","F3","ЦФЫВ","Главы и карта мира","Вещи и снаряжение",
			"Земли гильдии","Карта вылазок","Бой в вылазке","Пробел","×4","Кампании","Окна и настройки","Esc"]:
		if not _check(key in copy,"нет раздела или команды · "+key): return false
	return true


func _scrolling() -> bool:
	var bar: VScrollBar = help.get_v_scroll_bar()
	_key(KEY_DOWN)
	if not _check(help.has_focus(),"Стрелка вниз переводит фокус на список"): return false
	_key(KEY_DOWN)
	var step := bar.value
	_key(KEY_PAGEDOWN)
	if not _check(step>0 and bar.value>step,"стрелка и страница вниз"): return false
	_key(KEY_PAGEUP)
	_key(KEY_UP)
	if not _check(bar.value==0,"стрелка и страница вверх"): return false
	_key(KEY_END)
	if not _check(is_equal_approx(bar.value+bar.page,bar.max_value),"последняя строка"): return false
	_key(KEY_HOME)
	if not _check(bar.value==0,"первая строка"): return false
	var point := _bounds(help).get_center()
	_tap(point,false,MOUSE_BUTTON_WHEEL_DOWN)
	if not _check(bar.value>0,"прокрутка колесом"): return false
	_key(KEY_TAB)
	return _check(menu._campaigns.has_focus(),"Tab после списка переводит к действиям окна")


func _state() -> Array:
	var prefs = game._preferences
	return [game.page,game.snapshot.duplicate(true),prefs.config.encode_to_text(),prefs._stored,
			root.size,root.mode,root.content_scale_factor,game.muted,menu.muted,menu._screen.button_pressed,
			menu._levels.music.value,menu._levels.effects.value,menu._switches.music.button_pressed,
			menu._switches.effects.button_pressed]


func _type(term: String) -> void:
	for position in term.length():
		for down in [true,false]:
			var key := InputEventKey.new()
			key.unicode = term.unicode_at(position)
			key.keycode = term.to_upper().unicode_at(position) as Key
			key.pressed = down
			root.push_input(key,true)


func _search() -> bool:
	_tap(_bounds(help.search).get_center())
	if not _check(help.search.has_focus(),"курсор в поиске"): return false
	for term in ["I","Ш","m","Ь","З","ЦФЫВ","камера","эФфЕкТы","Пробел","поиск"]:
		help.search.clear()
		_type(term)
		await process_frame
		if not _check(not help._empty.visible and help.scroll_vertical==0, "поиск · %s · %s · %d"%[term,help.search.text,help.scroll_vertical]): return false
		if term in ["I","Ш"] and not _check(help._groups[0][1][0][0].visible
				and not help._groups[0][1][1][0].visible,"обе раскладки одной команды"): return false
		if term=="камера" and not _check(help._groups[1][0].visible and help._groups[2][0].visible
				and not help._groups[0][0].visible,"фильтр нескольких разделов"): return false
	_type("qqqqqqq")
	await process_frame
	if not _check(help._empty.visible, "пустая выдача"): return false
	_key(KEY_ESCAPE)
	return _check(help.search.text.is_empty() and not help._empty.visible and menu.visible,"Esc очищает поиск")


func _visit(origin: Control) -> bool:
	var entry: Button = origin._settings
	var before := _state()
	signals_seen.clear()
	_tap(_pixel(entry))
	if not _check(menu._back.has_focus() and _button(menu._controls) and menu._audio.visible,"вход в настройки"): return false
	_key(KEY_TAB)
	_key(KEY_RIGHT)
	for i in 4: await process_frame
	if not _check(help.visible and not menu._audio.visible and menu._controls.has_focus(),"вкладка Управление"): return false
	if not _layout() or not _scrolling(): return false
	if not await _search(): return false
	_tap(_pixel(menu._display))
	if not _check(_button(menu._screen) and not help.visible,"режим окна доступен на вкладке Экран"): return false
	var at := _pixel(menu._controls)
	_tap(at)
	await process_frame
	if not _second(at) or not _check(landed.is_empty() and help.visible and menu._controls.has_focus()
			and help.scroll_vertical==0,"двойной щелчок попал только на вкладку"): return false
	_key(KEY_ESCAPE)
	await process_frame
	return _check(not menu.visible and entry.has_focus() and game.pending.is_empty()
			and signals_seen.is_empty() and _state()==before,"возврат без команды, настройки и окно не изменились")


func _yard(home: Control) -> bool:
	_key(KEY_F2)
	if not _check(home._briefing.visible,"F2 открывает сведения"): return false
	_key(KEY_ESCAPE)
	_key(KEY_F3)
	if not _check(home._entrances.gate.has_focus(),"F3 выделяет ворота"): return false
	home._center(1.4)
	if not await _wait_for_camera(): return false
	var before: Vector2 = home._panorama.view.origin
	var event := InputEventKey.new()
	event.keycode = 0x412 # В в русской раскладке
	event.physical_keycode = KEY_D
	event.pressed = true
	root.push_input(event,true)
	if not _check(home._panorama.view.origin.x<before.x,"движение по физической D"): return false
	_key(KEY_0)
	return _check(is_equal_approx(home._target_zoom,0.8),"0 возвращает общий план")


func _run() -> void:
	var home_path := OS.get_environment("HOME")
	if not _check(home_path.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME")==home_path
			and OS.get_user_data_dir().begins_with(home_path+"/") and AudioServer.get_driver_name()=="Dummy",
			"нужен изолированный профиль без звука"): return
	if not await _start(): return
	menu = game._settings
	help = menu._help
	var path: String = game._preferences._path
	if not _check(path.begins_with(home_path+"/") and not FileAccess.file_exists(path),"чистые настройки"): return
	menu.changed.connect(func(): signals_seen.append("changed"))
	menu.fullscreen_requested.connect(func(_value): signals_seen.append("window"))
	menu.quit_requested.connect(func(): signals_seen.append("quit"))
	menu.campaigns_requested.connect(func(): signals_seen.append("campaigns"))
	game._preferences.saved.connect(func(_ok): signals_seen.append("save"))
	var home = game.get_node("Home")
	if not await _yard(home): return
	for screen in [home,game.get_node("Saves")]:
		if screen!=home:
			_tap(_pixel(home._buttons.saves))
			if not await _page("saves"): return
		for dimensions in [Vector2i(740,720),Vector2i(1280,720),Vector2i(1710,1040)]:
			root.size = dimensions
			for scale in [1.0,1.25]:
				root.content_scale_factor = scale
				for i in 3: await process_frame
				if not await _visit(screen): return
		print("GL_CONTROLS_CHECKED ",game.page)
	await create_timer(0.6).timeout
	if not _check(signals_seen.is_empty() and not FileAccess.file_exists(path)
			and not FileAccess.file_exists(path+".tmp"),"настройки не записывались"): return
	print("GL_CONTROLS_HELP_OK")
	quit(0)
