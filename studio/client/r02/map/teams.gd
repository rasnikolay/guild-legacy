extends ColorRect

signal requested(command: Dictionary)
signal chosen(slots: Array, refresh: bool)

const Navigator := preload("res://r02/map/navigator.gd")
var _picture := preload("res://r02/insignia/teams.gd").new()
var _title := Label.new()
var _status := Label.new()
var _back := Button.new()
var _pick: Array[Button] = []
var _start := Button.new()
var _details: Array[RichTextLabel] = []
var _route := {}
var _teams := []
var _waiting := ""
var _index := 0
var _reviewed := false
var _token := ""
var _reason := ""
var _stale := false


func _place(node: Control, rect: Rect2, size: int) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size
	node.add_theme_font_size_override("font_size", size)


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color("#101f29")
	_place(_title, Rect2(60, 20, 842, 50), 25)
	_title.clip_text = true
	_place(_back, Rect2(920, 20, 300, 50), 18)
	_back.text = "Отмена · вернуть А   Esc"
	_back.pressed.connect(cancel)
	_place(_picture, Rect2(60, 87, 1160, 150), 17)
	for i in 2:
		var column := RichTextLabel.new()
		_place(column, Rect2(60 + 590 * i, 258, 570, 230), 18)
		column.add_theme_font_size_override("normal_font_size", 18)
		column.focus_mode = FOCUS_ALL
		_details.append(column)
		var button := Button.new()
		_place(button, Rect2(60 + 325 * i, 618, 310, 60), 19)
		button.text = "Оставить строй " + ("А" if i == 0 else "Б")
		button.pressed.connect(_choose.bind(i))
		_pick.append(button)
	_place(_status, Rect2(60, 495, 1160, 108), 18)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place(_start, Rect2(720, 618, 500, 60), 20)
	_start.pressed.connect(_confirm)


func reset() -> void:
	hide()
	_picture.clear()
	_waiting = ""
	_token = ""
	_route = {}
	_teams = []
	_stale = false
	_reviewed = false


func open(route: Dictionary, drafts: Array, people: Array, reason: String) -> void:
	reset()
	_route = route
	_reason = reason
	_index = 0
	for slots in drafts:
		var heroes := []
		for person in people:
			if person.id in slots:
				heroes.append({"hero_id":person.id, "name":person.name})
		_teams.append({"slots":slots.duplicate(), "heroes":heroes, "reason":""})
	_title.text = "%s · %s · два строя" % [route.title, Navigator.condition(route)]
	_title.tooltip_text = _title.text
	_start.text = "Оба в фон ×2"
	_start.visible = reason.is_empty()
	_picture.present(_teams)
	for column in _details:
		column.text = ""
	show()
	_next()


func _next() -> void:
	if _index < 2:
		_waiting = "opening"
		_controls("Сверяем пять мест и прогноз каждого зала…")
		requested.emit({"op":"opening", "key":_route.key, "slots":_teams[_index].slots.duplicate()})
	elif _reason.is_empty():
		_waiting = "teams_preview"
		_reviewed = true
		_controls("Проверяем героев и вещи обоих отрядов…")
		requested.emit({"op":"teams_preview", "key":_route.key, "slots":[_teams[0].slots.duplicate(), _teams[1].slots.duplicate()]})
	else:
		_controls(_reason)


func receive(op: String, data: Dictionary) -> void:
	if not visible or op != _waiting:
		return
	_waiting = ""
	if _stale or Vector2i(int(data.get("route_id", -1)), int(data.get("difficulty", -1))) != Navigator.pair(_route):
		invalidate()
		return
	if op == "opening":
		var team: Dictionary = _teams[_index]
		var ids: Array = team.slots.filter(func(id): return id != "")
		if data.get("slots") != team.slots or data.get("hero_ids") != ids or not Navigator.matches_team(_route, data.hero_ids, ids):
			invalidate()
			return
		_show_forecast(team, data.get("opening", []))
		_picture.present(_teams)
		_index += 1
		_next()
		return
	if data.get("teams", []).size() != 2:
		invalidate()
		return
	for i in 2:
		if data.teams[i].slots != _teams[i].slots:
			invalidate()
			return
		_teams[i].reason = data.teams[i].reason
	_picture.present(_teams)
	var reason: String = data.get("reason", "")
	if data.get("allowed", false) and reason.is_empty():
		_token = data.get("key", "")
	if _token.is_empty() and reason.is_empty():
		reason = "Нет ключа общей отправки."
	_controls(reason)


func _show_forecast(team: Dictionary, rooms: Array) -> void:
	var lines := PackedStringArray(["Строй " + ("А" if _index == 0 else "Б") + " · прогноз после залпа"])
	for room in rooms:
		if int(room.room) == 1:
			team.opening = room
		var remains := PackedStringArray()
		for victim in room.get("remaining", []):
			remains.append("№%d · %d здоровья / %d щита" % [victim.id, victim.hp, victim.shield])
		lines.append("Зал %d · целей %d" % [room.room, room.targets])
		if not remains.is_empty():
			lines.append(", ".join(remains))
	if rooms.is_empty():
		lines.append("Нет прогноза для этих мест.")
	_details[_index].text = "\n".join(lines)
	_details[_index].scroll_to_line(0)


func _controls(message: String) -> void:
	_status.text = message + "\nВыбор А или Б меняет только строй на карте. Прогноз не гарантирует победу."
	if not _token.is_empty():
		_status.text += "\n«Оба в фон» отправит два отряда одновременно, по одному походу без заказа и повтора."
	_status.tooltip_text = _status.text
	_back.disabled = not _waiting.is_empty()
	for button in _pick:
		button.disabled = _back.disabled or _stale
	_start.disabled = _back.disabled or _stale or _token.is_empty()
	if not _back.disabled:
		_back.grab_focus()


func invalidate(message := "Состав или условия изменились. Вернитесь к отряду.") -> void:
	_stale = true
	_token = ""
	_picture.clear()
	for column in _details:
		column.text = ""
	_controls(message)


func failed(message: String) -> void:
	_waiting = ""
	invalidate(message)


func _confirm() -> void:
	if not is_visible_in_tree() or _start.disabled or _token.is_empty() or not _waiting.is_empty():
		return
	var key := _token
	_token = ""
	_waiting = "confirm"
	_controls("Проверяем общую отправку…")
	requested.emit({"op":"confirm", "key":key})


func confirming() -> bool:
	return visible and _waiting == "confirm"


func cancel() -> void:
	if visible and _waiting.is_empty():
		_finish(0)


func _choose(index: int) -> void:
	if visible and not _pick[index].disabled:
		_finish(index)


func _finish(index: int) -> void:
	var result: Array = _teams[index].slots.duplicate()
	var refresh := _reviewed or _stale
	reset()
	chosen.emit(result, refresh)
