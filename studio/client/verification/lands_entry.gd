extends "res://verification/desktop_click.gd"

# Как desktop_entry.gd, только в изолированном HOME. Оплата по часам Rust.
const PLOT := 2
const Lands := preload("res://studio/lands/lands.gd")
const Strip := preload("res://studio/desktop/resources/strip.gd")
var screen: Lands
var bar: Strip


func _show_strip() -> void:
	if not bar.is_visible_in_tree(): _click(game.get_node("Home")._menu)


func _from_atlas(keyboard := false) -> bool:
	_show_strip()
	if keyboard:
		bar.lands.grab_focus()
		_key(KEY_ENTER)
	else:
		_tap(_pixel(bar.lands))
	if not await _page("chapters"): return false
	var atlas = game.get_node("Chapters").world
	if not _check(atlas.is_visible_in_tree() and atlas.showing_lands, "земли на карте мира"): return false
	if keyboard:
		_key(KEY_HOME)
		for i in PLOT: _key(KEY_RIGHT)
		_key(KEY_ENTER)
	else:
		var point: Vector2 = atlas.terrain.get_global_rect().position + atlas.terrain.signs[PLOT].get_center()
		_tap(root.get_final_transform() * point)
		_click(atlas.get_node("Go"))
	if not await _page("home"): return false
	return _check(screen.visible and screen._index == PLOT and screen._map.detail == PLOT,
			"с карты открыт выбранный участок")


func _enter(button: Button, index: int) -> bool:
	_show_strip()
	if not _check(button.is_visible_in_tree() and not button.disabled, "доступный вход в земли"): return false
	var point := _pixel(button)
	_tap(point)
	if not await _page("home"): return false
	if not _check(screen.visible and screen._index == index and not game.get_node("Home").visible
			and not game.get_node("Outdoors").visible and screen._pending.is_empty(), "открыть только выбранную землю"): return false
	_tap(point, true)
	return _check(screen.visible and screen._index == index and game.pending.is_empty(), "второй щелчок не должен менять выбор")


func _returned() -> bool:
	if not await _page("home"): return false
	return _check(not screen.visible and game.get_node("Outdoors").visible and game.get_node("Home")._ledger.lands.has_focus(),
			"во дворе фокус должен вернуться к кнопке земель")


func _choose(destination: String) -> bool:
	if not is_instance_valid(screen._dialog): _click(screen._guard)
	await process_frame
	if not _check(is_instance_valid(screen._dialog) and not screen._dialog._choices[0].disabled, "выбор защитника"): return false
	_click(screen._dialog._choices[0])
	_click(screen._dialog.action)
	return await _page(destination)


func _copy() -> bool:
	if not await _from_atlas(): return false
	await process_frame
	if not await _choose("home") or not await _choose("saves"): return false
	var saves = game.get_node("Saves")
	if not _check(not screen.visible and saves._back.has_focus() and saves._confirm.visible, "сначала предложить отдельную копию"): return false
	_click(saves._confirm)
	if not await _page("home"): return false
	return _check(not screen.visible and game.snapshot.lands.plots[PLOT].guard == "", "не повторять назначение после переноса")


func _assign() -> bool:
	_show_strip()
	game._send({"op":"settle"})
	if not await _enter(bar.cells.wheat, PLOT): return false
	if not await _choose("home"): return false
	var plot: Dictionary = game.snapshot.lands.plots[PLOT]
	if not _check(plot.guard != "" and int(plot.rate) > 0, "назначить караул"): return false
	_key(KEY_ESCAPE)
	if not await _returned(): return false
	return _check(bar.data.plots.wheat.guard == plot.guard, "двор должен получить новый караул")


func _stale() -> bool:
	if not await _enter(bar.cells.wheat, PLOT): return false
	var guard: String = game.snapshot.lands.plots[PLOT].guard
	game._send({"op":"land", "key":"expired", "revision":screen._data.revision,
		"order":{"action":"recall", "index":PLOT}})
	while not game.pending.is_empty(): await process_frame
	if not _check(screen._retry.has_focus() and not game.last_error.is_empty()
			and game.snapshot.lands.plots[PLOT].guard == guard, "устаревший приказ не должен снимать караул"): return false
	_click(screen._retry)
	while not game.pending.is_empty(): await process_frame
	return _check(game.last_error.is_empty() and not screen._guard.disabled, "обновление после отказа")


func _upgrade() -> bool:
	while not screen._data.plots[PLOT].can_upgrade:
		await process_frame
	var plot: Dictionary = screen._data.plots[PLOT]
	_click(screen._improve)
	await process_frame
	var point := _pixel(screen._dialog.action)
	_tap(point)
	_tap(point, true)
	if not await _page("home"): return false
	var paid: Dictionary = game.snapshot.lands.plots[PLOT]
	if not _check(paid.remaining_secs > 0 and int(paid.stock) == int(plot.stock) - int(plot.cost[PLOT]),
			"двойное нажатие должно оплатить только одно улучшение"): return false
	while int(screen._data.plots[PLOT].stock) == 0:
		await process_frame
	_click(screen._back)
	return await _returned()


func _restart() -> bool:
	var saved: Dictionary = bar.data.plots.wheat
	var path: String = game.studio_root
	game.free()
	game = load("res://studio/main.tscn").instantiate()
	game.studio_root = path
	game.muted = true
	root.add_child(game)
	if not await _page("home"): return false
	var plot: Dictionary = game.get_node("Home")._ledger.bar.data.plots.wheat
	return _check(plot.guard == saved.guard and int(saved.stock) > 0 and int(plot.stock) >= int(saved.stock)
			and (plot.remaining_secs > 0 or plot.level == 1), "перезапуск должен сохранить караул, запас и заказ")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/"), "только изолированный HOME"): return
	deadline += 55000
	if not await _start(): return
	root.size = Vector2i(1280,720)
	screen = game._lands
	bar = game.get_node("Home")._ledger.bar
	if not await _copy(): return
	if not await _assign(): return
	print("GL_LANDS_ENTRY_GUARD_OK")
	if not await _stale() or not await _upgrade() or not await _restart(): return
	screen = game._lands
	bar = game.get_node("Home")._ledger.bar
	if not await _enter(bar.cells.wheat, PLOT): return
	_click(screen._back)
	root.close_requested.emit()
	if not _check(game._quit_after_save and not game._closing, "выход должен дождаться ответа земель"): return
	while not game._closing: await process_frame
	if not _check(game._bridge == null and not screen.visible, "штатный выход после сохранения"): return
	print("GL_LANDS_ENTRY_OK")
