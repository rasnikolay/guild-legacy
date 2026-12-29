extends Control

const Company := preload("res://r02/insignia/company.gd")
const TEXT := Color("#fff1d2")
const MUTED := Color("#bcd0d4")
var _teams: Array = []


func _init() -> void:
	custom_minimum_size = Vector2(1160, 150)
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true


func clear() -> void:
	_teams.clear()
	queue_redraw()


func present(teams: Array) -> void:
	clear()
	if teams.size() != 2:
		return
	for team in teams:
		if not team is Dictionary or not team.get("slots") is Array or team.slots.size() != 5:
			return
	_teams = teams.duplicate(true)


func _draw() -> void:
	for index: int in _teams.size():
		var team: Dictionary = _teams[index]
		var y := 76 * index
		var names := {}
		for person in team.get("heroes", []):
			names[str(person.hero_id)] = str(person.name)
		var colors := Company.palette(names.keys())
		draw_rect(Rect2(0, y, 1160, 72), Color("#142934"))
		draw_string(get_theme_default_font(), Vector2(14, y + 31), "А" if index == 0 else "Б",
				HORIZONTAL_ALIGNMENT_LEFT, 34, 24, TEXT)
		for i: int in 5:
			var x := 52 + i * 220 + (8 if i >= 2 else 0)
			var id := str(team.slots[i]) if team.slots[i] != null else ""
			draw_rect(Rect2(x, y + 4, 216, 36), Color("#25414a") if i < 2 else Color("#203642"))
			draw_string(get_theme_default_font(), Vector2(x + 6, y + 28),
					("Перед " + str(i + 1)) if i < 2 else ("Тыл " + str(i - 1)),
					HORIZONTAL_ALIGNMENT_LEFT, 70, 15, MUTED)
			if colors.has(id):
				Company.portrait(self, Vector2(x + 89, y + 22), colors[id], 12)
			var caption: String = names.get(id, "—" if id.is_empty() else "№" + id)
			draw_string(get_theme_default_font(), Vector2(x + 102, y + 28), caption,
					HORIZONTAL_ALIGNMENT_LEFT, 110, 17, TEXT)
		draw_string(get_theme_default_font(), Vector2(52, y + 63), _detail(team),
				HORIZONTAL_ALIGNMENT_LEFT, 1096, 16, MUTED)


static func _detail(team: Dictionary) -> String:
	var reason: String = team.get("reason", "")
	if not reason.is_empty():
		return reason
	var opening = team.get("opening")
	if opening is Dictionary and opening.has("room") and opening.get("remaining") is Array:
		var targets := PackedStringArray()
		for row in opening.remaining:
			targets.append("№%d  %d / %d" % [int(row.id), int(row.hp), int(row.shield)])
		if not targets.is_empty():
			return "Прогноз · зал %d · враги после залпа · в строю %s · здоровье / щит    %s" % [
					int(opening.room), str(int(opening.targets)) if opening.has("targets") else "—", "    ".join(targets)]
	return "Выбранный строй · нет прогноза по целям"
