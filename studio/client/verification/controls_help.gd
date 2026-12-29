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
			and button.get_theme_font_size("font_size")*pixels>=16
			and button.get_combined_minimum_size().x<=button.size.x
			and Rect2(Vector2.ZERO,root.size).encloses(box.grow(3)),"кнопка и фокус · "+button.text)


func _layout() -> bool:
	var area := _bounds(help)
	var list := _bounds(help.scroll)
	var bar: VScrollBar = help.scroll.get_v_scroll_bar()
	if not _check(Rect2(Vector2.ZERO,root.size).encloses(area) and area.encloses(list)
			and _button(help.back) and help.back.has_focus() and bar.visible
			and bar.page>0 and bar.page<bar.max_value and _bounds(bar).size.x>=40
			and not help.scroll.get_h_scroll_bar().visible,"экран и полоса прокрутки"): return false
	var text := PackedStringArray()
	for node in help.find_children("*","Control",true,false):
		if not _check(not (node is LineEdit or node is TextEdit or node is Slider)
				and (not node is BaseButton or node==help.back),"справочник только для чтения"): return false
		if not node is Label: continue
		var label := node as Label
		text.append(label.text)
		var bounds := _bounds(label)
		var px := label.get_theme_font_size("font_size")
		if not _check(px*bounds.size.y/label.size.y>=16 and label.get_line_count()<=label.get_visible_line_count(),
				"читаемость · %s · %s"%[label.text,bounds]): return false
		if help.scroll.is_ancestor_of(label):
			if label.text in ["Инвентарь и склад","Карта мира · Главы и земли","Характеристики и Школы"]:
				if not _check(list.encloses(bounds), "быстрые переходы видны сразу · "+label.text): return false
			if not _check(bounds.position.x>=list.position.x and bounds.end.x<=_bounds(bar).position.x+1,
					"строка внутри столбца · "+label.text): return false
		elif not _check(area.encloses(bounds) and not bounds.intersects(list)
				and not bounds.intersects(_bounds(help.back)),"заголовок и подсказка за пределами списка"): return false
	var copy := "\n".join(text)
	for key in ["Управление","I  ·  Ш","M  ·  Ь","P  ·  З","Двор","F2","F3","Ц Ф Ы В","Главы и карта мира","Списки и снаряжение",
			"Земли гильдии","метка участка","Карта вылазок","Бой в вылазке","Пробел","×4","Настройки и возврат","Esc"]:
		if not _check(key in copy,"нет раздела или команды · "+key): return false
	return true


func _scrolling() -> bool:
	var bar: VScrollBar = help.scroll.get_v_scroll_bar()
	_key(KEY_TAB)
	if not _check(help.scroll.has_focus(),"Tab переводит фокус на список"): return false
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
	var point := _bounds(help.scroll).get_center()
	_tap(point,false,MOUSE_BUTTON_WHEEL_DOWN)
	if not _check(bar.value>0,"прокрутка колесом"): return false
	_key(KEY_TAB)
	return _check(help.back.has_focus(),"Tab остаётся внутри справочника")


func _state() -> Array:
	var prefs = game._preferences
	return [game.page,game.snapshot.duplicate(true),prefs.config.encode_to_text(),prefs._stored,
			root.size,root.mode,root.content_scale_factor,game.muted,menu.muted,menu._screen.button_pressed,
			menu._levels.music.value,menu._levels.effects.value,menu._switches.music.button_pressed,
			menu._switches.effects.button_pressed]


func _visit(origin: Control) -> bool:
	var entry: Button = origin._settings
	var before := _state()
	signals_seen.clear()
	_tap(_pixel(entry))
	if not _check(menu._back.has_focus() and _button(menu._controls),"вход из настроек"): return false
	_key(KEY_TAB)
	if not _check(menu._controls.has_focus(),"Управление доступно с клавиатуры"): return false
	_key(KEY_ENTER)
	for i in 4: await process_frame
	if not _layout() or not _scrolling(): return false
	_key(KEY_ESCAPE)
	if not _check(not help.visible and menu.visible and menu._controls.has_focus(),"Esc к Управлению"): return false
	var at := _pixel(menu._controls)
	_tap(at)
	await process_frame
	if not _second(at) or not _check(landed.is_empty() and help.back.has_focus()
			and help.scroll.scroll_vertical==0,"повторное открытие и двойной щелчок"): return false
	at = _pixel(help.back)
	_tap(at)
	if not _second(at) or not _check(landed.is_empty() and menu._controls.has_focus()
			and not help.visible,"двойной щелчок назад не активирует настройки"): return false
	_key(KEY_ENTER)
	_key(KEY_END)
	_key(KEY_ESCAPE)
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
