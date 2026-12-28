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
		var seen := {}
		for target in opening.remaining:
			if not _valid_target(target) or seen.has(int(target.id)):
				return []
			seen[int(target.id)] = true
		return opening.remaining
	return []


static func _valid_target(target: Variant) -> bool:
	if not target is Dictionary:
		return false
	for field in ["id", "hp", "shield"]:
		var value: Variant = target.get(field)
		if not (value is int or value is float) or value < 0 or int(value) != value:
			return false
	return target.id >= 1 and target.id <= 5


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


static func _numbers_for_volley(hit: Dictionary) -> bool:
	for key in ["actor_id", "action_id", "victim_id", "tick", "hp", "shield", "damage", "shield_loss"]:
		var value: Variant = hit.get(key)
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value < 0 or value != int(value):
			return false
	return hit.action_id > 0 and hit.victim_id >= 1 and hit.victim_id <= 5


static func valid_hits(hits: Variant) -> bool:
	if not hits is Array or hits.is_empty():
		return false
	for hit in hits:
		if not hit is Dictionary or not _numbers_for_volley(hit):
			return false
	return true


# Один Мощный удар участника в начальном залпе. На старых правилах
# одно действие могло оставить несколько контактов с разными целями.
static func shield_hits(battle: Dictionary, actor: int) -> Array:
	var hits: Variant = battle.get("volley_hits")
	var ticks: Variant = battle.get("ticks")
	if not valid_hits(hits) or typeof(ticks) not in [TYPE_INT, TYPE_FLOAT] or ticks != int(ticks):
		return []
	var actions := {}
	var targets := {}
	var losses := []
	for hit in hits:
		var author := int(hit.actor_id)
		var action := Vector2i(int(hit.tick), int(hit.action_id))
		var key := Vector2i(author, int(hit.victim_id))
		if hit.tick >= ticks or actions.get(author, action) != action or targets.has(key):
			return []
		targets[key] = true
		actions[author] = action
		if author == actor and hit.shield_loss > 0:
			losses.append(hit)
	return losses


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
			totals[id] = [0, 0, 0, 0]
		totals[id][0] += int(hit.damage)
		totals[id][1] += int(hit.shield_loss)
		totals[id][2] = int(hit.hp)
		totals[id][3] = int(hit.shield)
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
		summary.append("Цель №%d    ·    здоровье %d (−%d)    ·    щит %d (−%d)" % [id, totals[id][2], totals[id][0], totals[id][3], totals[id][1]])
	return "\n".join(summary) + "\n\nПо попаданиям · потеря → остаток\n" + "\n".join(lines)


static func _ordered_after(rows: Array, after: Variant) -> Array:
	if not after is Array or after.size() != rows.size():
		return []
	var by_id := {}
	for target in after:
		if not _valid_target(target):
			return []
		var id := int(target.id)
		if by_id.has(id):
			return []
		by_id[id] = target
	var ordered := []
	for row in rows:
		var id := int(row.id)
		if not by_id.has(id):
			return []
		ordered.append(by_id[id])
		by_id.erase(id)
	return ordered


func report(battle: Dictionary, members: Array, who: String, attempt := "", personal := {}) -> void:
	# All three records belong to this archived battle only. A last hit
	# can precede a shield change on the same step.
	var room := int(battle.room)
	var opening: Variant = battle.get("opening")
	var rows := remaining(opening)
	if opening is Dictionary and opening.get("room", room) != room:
		rows = []
	var hits: Variant = battle.get("volley_hits")
	var after := _ordered_after(rows, battle.get("volley_remaining"))
	if opening == null and valid_hits(hits):
		# Memory of a finished room carries no forecast. Only the target IDs
		# come from contacts, never the HP or shield after the step.
		var ids := {}
		for hit in hits:
			ids[int(hit.victim_id)] = {"id":int(hit.victim_id)}
		after = _ordered_after(ids.values(), battle.get("volley_remaining"))
	var action := preload("res://r02/insignia/sweep_preview.gd").report(battle, members, attempt)
	if personal.is_empty():
		_column(0, "Прогноз при входе · после залпа", forecast(rows))
	else:
		_column(0, "Факт · " + who, personal.line)
		members = members.duplicate(true)
		for member in members:
			member.name = "№%s %s" % [member.hero_id, member.name]
	if not action.is_empty() and (personal.is_empty() or battle.sweep_pair.hero_id == personal.hero_id):
		var panel := _columns[0]
		panel.push_color(Color("#8de4ca"))
		panel.add_text("\n\nФакт · отдельное действие\n" if personal.is_empty() else "\n\nПопадания этого приёма\n")
		panel.pop()
		panel.add_text(action)
	if not personal.is_empty() and not rows.is_empty():
		_columns[0].add_text("\n\nПрогноз при входе · после залпа\n" + forecast(rows))
	var body := "Остаток после залпа не записан." if after.is_empty() else forecast(after)
	if valid_hits(hits):
		body += "\n\nПри последнем попадании · в скобках потери за залп\n" + contacts(hits, members)
	_column(1, "Факт после залпа · с эффектами шага", body)
	_open(room, who, "К итогу" if personal.is_empty() else "К герою")


func leave() -> void:
	hide()
	for panel in _columns:
		panel.clear()
	_title.text = ""
	_title.tooltip_text = ""
	closed.emit()
