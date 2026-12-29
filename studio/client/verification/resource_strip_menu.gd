extends "res://verification/desktop_click.gd"

const Ledger := preload("res://studio/desktop/ledger.gd")
const UI := preload("res://studio/design/ui.gd")
var panel: Control
var selector: OptionButton
var popup: PopupMenu


func _open() -> bool:
	_tap(_pixel(panel.bar.all))
	_key(KEY_TAB)
	_key(KEY_TAB)
	_key(KEY_ENTER)
	for i in 3: await process_frame
	return _check(popup.visible and popup.item_count == 13, "Tab и Enter должны открыть все строки")


func _row_height() -> float:
	var font := popup.get_theme_font("font")
	return font.get_height(popup.get_theme_font_size("font_size")) + popup.get_theme_constant("v_separation")


func _readable() -> bool:
	var scale := root.get_final_transform().get_scale().y
	var points := popup.get_theme_font_size("font_size")
	print("RESOURCE_MENU ", root.size, " ", root.content_scale_factor, " ", points * scale, " ", _row_height() * scale)
	return _check(points * scale >= UI.TYPE.control.x - 0.1 and _row_height() * scale >= UI.HIT - 0.1
			and root.get_visible_rect().encloses(Rect2(popup.position, popup.size)),
			"текст и строка должны сохранять размеры в пикселях окна")


func _mouse() -> bool:
	var margin := popup.get_theme_stylebox("panel").get_margin(SIDE_TOP)
	var position := Vector2(popup.position) + Vector2(popup.size.x / 2.0, margin + 4.5 * _row_height())
	_tap(root.get_final_transform() * position)
	await process_frame
	return _check(not popup.visible and panel.visible and panel._key == "stone",
			"щелчок по строке должен выбрать камень, оставив сводку открытой")


func _keyboard() -> bool:
	for i in popup.item_count - 1: _key(KEY_DOWN)
	await process_frame
	_key(KEY_ENTER)
	await process_frame
	if not _check(panel._key == "ink" and selector.has_focus() and not popup.visible,
			"стрелки и Enter должны выбрать последнюю строку"): return false
	_key(KEY_ENTER)
	await process_frame
	_key(KEY_ESCAPE)
	await process_frame
	return _check(panel._key == "ink" and panel.visible and selector.has_focus() and not popup.visible,
			"Esc должен отменить только выпадающий выбор")


func _pins() -> bool:
	var bar = panel.bar
	for key in ["ink","food","herbs"]:
		panel._choose(Ledger.NAMES.keys().find(key) + 1)
		_tap(_pixel(panel._pin))
		if not _check(bar.cells[key].visible, "новое закрепление должно попадать на панель"): return false
	if not _check(bar.cells.gold.visible and not bar.cells.ink.visible and panel._overflow.visible
			and panel._overflow.text.contains("2 из 3") and not bar.all.tooltip_text.is_empty(),
			"сводка должна объяснять, почему вверху только два закрепления"): return false
	root.size = Vector2i(1280,720)
	for i in 3: await process_frame
	if not _check(bar.cells.ink.visible and bar.cells.food.visible and bar.cells.herbs.visible
			and not panel._overflow.visible and bar.order().slice(0,4) == ["gold","ink","food","herbs"],
			"после расширения должны вернуться все три закрепления"): return false
	_key(KEY_ESCAPE)
	return _check(bar.all.has_focus(), "выход должен вернуть фокус к полному списку")


func _run() -> void:
	if not await _start(): return
	var home = game.get_node("Home")
	_tap(_pixel(home._menu))
	panel = home._ledger
	selector = panel._selector
	popup = selector.get_popup()
	root.size = Vector2i(740,720)
	for factor in [1.0,1.25]:
		root.content_scale_factor = factor
		for i in 3: await process_frame
		if not await _open() or not _readable() or not await _mouse(): return
		_key(KEY_ESCAPE)
		if not await _open() or not await _keyboard(): return
		if factor == 1.0: _key(KEY_ESCAPE)
	if not await _pins(): return
	print("RESOURCE_STRIP_MENU_OK")
	quit(0)
