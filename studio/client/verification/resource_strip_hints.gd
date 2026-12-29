extends "res://verification/desktop_click.gd"

var home: Control
var panel: Control
var bar: Control


func _move(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	root.push_input(event)


func _tips() -> Array:
	# Штатное окно мыши и подпись фокуса видны независимо друг от друга.
	var owners := []
	for window in root.get_embedded_subwindows():
		if window is PopupPanel and window.visible and home.is_ancestor_of(window):
			owners.append(str(window.get_parent().name))
	if panel._hint.is_visible_in_tree():
		owners.append(str(panel._owner.name))
	return owners


func _switch(early: bool) -> bool:
	_move(Vector2(4,4))
	bar.people.grab_focus()
	_key(KEY_TAB)
	if not _check(bar.cells.gold.has_focus(), "Tab должен выделить золото"): return false
	_move(_pixel(bar.cells.wood))
	await create_timer(0.13 if early else 0.9).timeout
	if not _check(bar.cells.gold.has_focus() and root.gui_get_hovered_control() == bar.cells.wood
			and _tips() == ([] if early else ["wood"]), "мышь должна управлять подсказкой древесины"): return false
	_key(KEY_TAB)
	if not _check(_tips().is_empty(), "Tab должен сразу снять подсказку мыши"): return false
	await create_timer(0.9).timeout
	var tips := _tips()
	print("RESOURCE_HINT ", root.size, " ", root.content_scale_factor, " ", _pixel(bar.cells.wood), " early=", early, " ", tips)
	return _check(bar.cells.metal.has_focus() and tips == ["metal"] and panel._hint.text == bar.cells.metal.tooltip_text,
			"после Tab должна остаться только подсказка металла")


func _details() -> bool:
	_key(KEY_ENTER)
	await create_timer(0.8).timeout
	if not _check(panel.visible and panel._key == "metal" and panel.back.has_focus() and _tips().is_empty(),
			"Enter должен открыть выбранный металл без подсказок поверх сводки"): return false
	_key(KEY_ESCAPE)
	await create_timer(0.8).timeout
	return _check(not panel.visible and bar.cells.metal.has_focus() and _tips().is_empty(),
			"возврат должен сохранить фокус без прежней подсказки")


func _back_to_mouse() -> bool:
	_move(_pixel(bar.cells.wood) + Vector2(1,0))
	await create_timer(0.9).timeout
	if not _check(_tips() == ["wood"] and bar.cells.metal.has_focus(),
			"новое движение по той же кнопке должно вернуть управление мыши"): return false
	return await _details()


func _escape() -> bool:
	_key(KEY_ESCAPE)
	await create_timer(0.9).timeout
	return _check(_tips().is_empty() and bar.cells.metal.has_focus(),
			"один Esc должен закрыть подсказку, сохранив фокус")


func _stationary_click() -> bool:
	_tap(_pixel(bar.cells.wood))
	if not await _page("home"): return false
	if not _check(game._lands.visible and game._lands._index == bar.data.plots.wood.index
			and _tips().is_empty(), "щелчок без нового движения должен открыть участок древесины"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	return _check(home.visible and bar.lands.has_focus(), "выход с участка должен вернуть фокус к землям")


func _to_building(early: bool) -> bool:
	bar.cells.gold.grab_focus()
	await create_timer(0.9).timeout
	if not _check(_tips() == ["gold"], "фокус должен показать золото"): return false
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	if not _check(home._menu.has_focus() and not bar.is_visible_in_tree(), "выход из дел гильдии"): return false
	_move(_pixel(home._buttons.tavern))
	await create_timer(0.13 if early else 0.9).timeout
	if not _check(root.gui_get_hovered_control() == home._buttons.tavern
			and _tips().is_empty(), "над таверной не должно быть окна подсказки"): return false
	_key(KEY_ENTER)
	bar.cells.gold.grab_focus()
	_key(KEY_TAB)
	await create_timer(0.9).timeout
	return _check(bar.cells.metal.has_focus() and _tips() == ["metal"],
			"после Tab подсказка вывески не должна перекрывать подсказку металла")


func _visit(button: Button, destination: Control, page := "home") -> bool:
	_move(Vector2(4,4))
	var source: Button = button if button.is_visible_in_tree() else home._close
	source.grab_focus()
	_move(_pixel(bar.cells.wood))
	await create_timer(0.9).timeout
	if not _check(source.has_focus() and _tips() == ["wood"], "фокус входа и мышь на древесине"): return false
	if source != button:
		_key(KEY_ESCAPE)
		button.grab_focus()
	_key(KEY_ENTER)
	if not await _page(page): return false
	await create_timer(0.9).timeout
	if not _check(destination.is_visible_in_tree() and not home.visible and _tips().is_empty(),
			"подсказка не должна остаться в другом помещении"): return false
	if page == "chapters" and not _check(destination.showing_lands, "открыт слой земель"): return false
	_key(KEY_ESCAPE)
	if not await _page("home"): return false
	return _check(home.visible and button.has_focus() and _tips().is_empty(),
			"возврат должен выделить вход без подсказки древесины")


func _run() -> void:
	var isolated := OS.get_environment("HOME")
	if not _check(AudioServer.get_driver_name() == "Dummy" and isolated.begins_with("/private/tmp/gl-")
			and OS.get_environment("CFFIXED_USER_HOME") == isolated and OS.get_user_data_dir().begins_with(isolated + "/"),
			"нужны Dummy и изолированный HOME"): return
	deadline += 15000
	if not await _start(): return
	home = game.get_node("Home")
	panel = home._ledger
	bar = panel.bar
	for width in [1280,740]:
		root.size = Vector2i(width,720)
		root.content_scale_factor = 1.0 if width == 1280 else 1.25
		for i in 3: await process_frame
		_tap(_pixel(home._menu))
		if not await _switch(false) or not await _details(): return
		if not await _switch(true) or not await _back_to_mouse(): return
		if not await _switch(false) or not await _escape() or not await _stationary_click(): return
		if not await _to_building(width == 740): return
		if not await _visit(bar.lands, game.get_node("Chapters").world, "chapters"): return
		if not await _visit(home._buttons.tavern, game._tavern): return
	print("RESOURCE_STRIP_HINTS_OK")
	quit(0)
