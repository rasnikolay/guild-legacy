extends ColorRect

signal closed()

var _title := Label.new()
var _back := Button.new()
var _columns: Array[RichTextLabel] = []


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -640
	offset_right = 640
	offset_top = -360
	offset_bottom = 360
	color = Color("#101e26")
	_place(_title, Rect2(40, 24, 868, 52))
	_title.add_theme_font_size_override("font_size", 26)
	_title.clip_text = true
	_place(_back, Rect2(926, 24, 314, 52))
	_back.pressed.connect(leave)
	for i in 2:
		var panel := RichTextLabel.new()
		_place(panel, Rect2(40 + i * 610, 98, 590, 584))
		panel.focus_mode = FOCUS_ALL
		panel.add_theme_font_size_override("normal_font_size", 19)
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#19323d")
		style.set_content_margin_all(18)
		panel.add_theme_stylebox_override("normal", style)
		_columns.append(panel)
	hide()


func _place(node: Control, rect: Rect2) -> void:
	add_child(node)
	node.position = rect.position
	node.size = rect.size


static func remaining(opening: Variant) -> Array:
	if opening is Dictionary and opening.get("remaining") is Array:
		return opening.remaining
	return []


static func forecast(rows: Array) -> String:
	var lines := PackedStringArray()
	for target in rows:
		lines.append("Цель №%d    ·    здоровье %d    ·    щит %d" % [int(target.id), int(target.hp), int(target.shield)])
	return "\n\n".join(lines) if not lines.is_empty() else "Прогноз по целям не записан."


func _column(index: int, heading: String, body: String) -> void:
	var panel := _columns[index]
	panel.clear()
	panel.push_color(Color("#ffda99"))
	panel.add_text(heading + "\n\n")
	panel.pop()
	panel.add_text(body)
	panel.scroll_to_line(0)


func _open(room: int, who: String, back: String) -> void:
	_title.text = "Кого задел залп · зал %d · %s" % [room, who]
	_title.tooltip_text = _title.text
	_back.text = back + "   Esc"
	show()
	_back.grab_focus()


func compare(sets: Array, room: int, who: String) -> void:
	for i in 2:
		var row: Dictionary = sets[i]
		var preview: Variant = row.get("preview")
		var body: String = row.get("reason", "")
		if body.is_empty():
			var rows := remaining(preview.get("opening") if preview is Dictionary else null)
			body = forecast(rows)
		_column(i, "%s · прогноз после залпа" % row.name, body)
	_open(room, who, "К сравнению")


static func contacts(hits: Array, members: Array) -> String:
	var names := {}
	for member in members:
		if member.has("actor_id"):
			names[int(member.actor_id)] = member.name
	var lines := PackedStringArray()
	var totals := {}
	var last := []
	for hit in hits:
		var id := int(hit.victim_id)
		if not totals.has(id):
			totals[id] = [0, 0]
		totals[id][0] += int(hit.damage)
		totals[id][1] += int(hit.shield_loss)
		var actor := int(hit.actor_id)
		var action := [int(hit.tick), actor, hit.action_id]
		if action != last:
			last = action
			var who: String = names.get(actor, "Участник боя №%d" % actor)
			lines.append("Шаг %d · %s" % [int(hit.tick), who])
		lines.append("№%d    здоровье −%d → %d    щит −%d → %d" % [
			int(hit.victim_id), int(hit.damage), int(hit.hp), int(hit.shield_loss), int(hit.shield)])
	var summary := PackedStringArray()
	var ids := totals.keys()
	ids.sort()
	for id in ids:
		summary.append("Цель №%d    ·    урон %d    ·    снято щита %d" % [id, totals[id][0], totals[id][1]])
	return "\n".join(summary) + "\n\nПо попаданиям · потеря → остаток\n" + "\n".join(lines)


func report(battle: Dictionary, members: Array, who: String) -> void:
	var rows := remaining(battle.get("opening"))
	var left := forecast(rows)
	if battle.get("remaining") is Array and not battle.remaining.is_empty():
		left += "\n\nФакт после залпа\n\n" + forecast(battle.remaining)
	_column(0, "Прогноз при входе · после залпа", left)
	var detail := "Показаны потери от залпа. Щит может появиться после попадания.\n\n"
	_column(1, "Факт · все участники", detail + contacts(battle.volley_hits, members))
	_open(int(battle.room), who, "К итогу")


func leave() -> void:
	hide()
	closed.emit()
