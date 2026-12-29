extends "res://verification/lands_entry.gd"

# Одна карта при переходе из двора на участок, смене участка и возврате.
var atlas


func _detail(index: int) -> bool:
	_click(atlas.get_node("Go"))
	if not await _page("home"): return false
	for i in 120:
		if screen._pending.is_empty() and screen._map.marks[index].has_focus(): break
		await process_frame
	return _check(screen.is_visible_in_tree() and screen._pending.is_empty() and screen._map.detail == index
			and screen._map.marks[index].has_focus(), "деталь и фокус должны соответствовать выбору на карте")


func _back_at(index: int, zoom: float) -> bool:
	_key(KEY_ESCAPE)
	if not await _page("chapters"): return false
	var map = atlas.terrain
	var frame := Rect2(Vector2.ZERO, map.size)
	return _check(atlas.is_visible_in_tree() and atlas.showing_lands and map.has_focus()
			and int(atlas._plots[atlas._site].index) == index and atlas._region.text == atlas._plots[atlas._site].name
			and is_equal_approx(zoom, map.zoom) and frame.encloses(map.signs[atlas._site])
			and frame.has_point(map._pin(atlas._site)), "после Esc должны быть видны метка и название последнего участка при прежнем масштабе")


func _return_after_move() -> bool:
	var home = game.get_node("Home")
	_click(home._ledger.lands)
	if not await _page("chapters"): return false
	var map = atlas.terrain
	_key(KEY_HOME)
	for i in 5: _key(KEY_PLUS)
	_key(KEY_HOME)
	var saved_zoom: float = map.zoom
	if not _check(saved_zoom > 2.0, "карта должна быть увеличена"): return false
	if not await _detail(0): return false
	var revision: String = game.snapshot.revision
	_key(KEY_RIGHT)
	_key(KEY_RIGHT)
	if not _check(screen._map.detail == PLOT and game.pending.is_empty() and game.snapshot.revision == revision,
			"стрелки должны выбирать другой участок без записи"): return false
	if not await _back_at(PLOT, saved_zoom): return false
	var frame: Rect2 = map.frame
	if not await _detail(PLOT) or not await _back_at(PLOT, saved_zoom): return false
	if not _check(frame.is_equal_approx(map.frame), "повторное открытие видимого участка не должно сдвигать карту"): return false
	_click(atlas.get_node("Chapters"))
	_click(atlas.get_node("Lands"))
	if not _check(atlas._site == PLOT and map.frame.is_equal_approx(frame), "смена слоя не должна сбрасывать выбор или вид"): return false
	_key(KEY_ESCAPE)
	return await _page("home") and await _wait_for_camera()


func _return_after_order() -> bool:
	_key(KEY_M)
	if not await _page("chapters"): return false
	_click(atlas.get_node("Lands"))
	_key(KEY_0)
	_key(KEY_HOME)
	_key(KEY_RIGHT)
	_key(KEY_RIGHT)
	if not await _detail(PLOT) or not await _choose("home"): return false
	if not await _back_at(PLOT, 1.0): return false
	var plot: Dictionary = game.snapshot.lands.plots[PLOT]
	return _check(plot.guard != "" and atlas._progress.text.contains(plot.guard_name)
			and atlas._count.text.contains("+" + str(plot.rate) + "/мин") and int(plot.rate) > 0,
			"сразу при возврате на карту должны отображаться новый караул и реальная добыча")


func _run() -> void:
	var home := OS.get_environment("HOME")
	if not _check(home.begins_with("/private/tmp/gl-") and OS.get_environment("CFFIXED_USER_HOME") == home
			and OS.get_user_data_dir().begins_with(home + "/"), "только изолированный HOME"): return
	deadline += 45000
	if not await _start(): return
	screen = game._lands
	bar = game.get_node("Home")._ledger.bar
	atlas = game.get_node("Chapters").world
	if not await _copy(): return
	for width in [1280, 740]:
		root.size = Vector2i(width, 720)
		root.content_scale_factor = 1.25 if width == 740 else 1.0
		await process_frame
		await process_frame
		if not await _return_after_move(): return
	if not await _return_after_order(): return
	print("GL_ATLAS_RETURN_OK")
	quit(0)
