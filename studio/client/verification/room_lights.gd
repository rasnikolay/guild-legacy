extends SceneTree

const Lights := preload("res://r02/insignia/room_lights.gd")
var _lights := Lights.new()


func _initialize() -> void:
	_check.call_deferred()


func _shows(id: String, data: Array, expected: Array) -> bool:
	_lights.present(id, data)
	if _lights.visible != (not id.is_empty()):
		return false
	if id.is_empty():
		if not _lights.accessibility_name.is_empty():
			return false
	elif not _lights.accessibility_name.begins_with("Герой №" + id + " ·"):
		return false
	for i in 3:
		var number := _lights.get_child(i) as Label
		if number.text != expected[i] or number.accessibility_name.is_empty() != id.is_empty():
			return false
		if number.text == "?" and not number.accessibility_name.contains("нет прогноза"):
			return false
	return true


func _layout() -> bool:
	if _lights.mouse_filter != Control.MOUSE_FILTER_IGNORE or _lights.focus_mode != Control.FOCUS_NONE:
		return false
	for factor: float in [1.0, 1.5]:
		var bounds := Rect2(Vector2(552,20) * factor, Vector2(232,48) * factor)
		if _lights.size * factor != bounds.size:
			return false
		for i in 3:
			var number := _lights.get_child(i) as Label
			var rect := Rect2(bounds.position + number.position * factor, number.size * factor)
			if not bounds.encloses(rect) or rect.position.x < bounds.position.x + (78 * i + 41)*factor:
				return false
			if number.mouse_filter != Control.MOUSE_FILTER_IGNORE or number.focus_mode != Control.FOCUS_NONE:
				return false
	return true


func _check() -> void:
	root.add_child(_lights)
	if not _shows("1", [1,1,1], ["1","1","1"]) or not _shows("1", [1,4,1], ["1","4","1"]):
		push_error("При осмотре нужен прогноз выбранного пути")
		quit(1)
		return
	await process_frame
	if not _layout() or not (_lights.get_child(1) as Label).accessibility_name.contains("возможна пара"):
		push_error("Подписи должны помещаться в заголовок и пропускать ввод")
		quit(1)
		return
	for missing in [[], [1,4], [1,null,1], [1,-1,1], [1,1.5,1]]:
		if not _shows("2", missing, ["?","?","?"]):
			push_error("Нельзя переносить прогноз на другого героя")
			quit(1)
			return
	if not _shows("1", [0,2,1], ["0","2","1"]) or not _shows("", [1,4,1], ["","",""]):
		push_error("Ноль целей и отсутствие выбора должны различаться")
		quit(1)
		return
	print("STUDIO_ROOM_LIGHTS_OK")
	quit()
