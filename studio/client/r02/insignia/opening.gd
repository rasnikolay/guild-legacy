extends HBoxContainer

# The ordinary strike modifier and the cost of the offer stay in their own rows.
const ICE := Color("#97e2f2")
var _label := Label.new()
var _shields: Array[int] = []


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	var seal := Control.new()
	seal.mouse_filter = MOUSE_FILTER_IGNORE
	seal.custom_minimum_size = Vector2(68, 32)
	add_child(seal)
	_label.mouse_filter = MOUSE_FILTER_IGNORE
	_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 16)
	add_child(_label)
	hide()


static func _pair(rows: Variant) -> bool:
	if not rows is Array or rows.size() != 2:
		return false
	for row in rows:
		if not row is Dictionary or row.get("shield") != 0:
			return false
		for key in ["id", "hp"]:
			var value: Variant = row.get(key)
			if not (value is int or value is float) or int(value) != value or value < 0:
				return false
		if row.id < 1 or row.id > 5:
			return false
	return rows[0].id != rows[1].id


static func first(opening: Dictionary, leader: String) -> Dictionary:
	var hit: Variant = opening.get("first_exchange")
	if not hit is Dictionary or leader.is_empty() or hit.get("hero_id") != leader:
		return {}
	if opening.get("room") != 1 or opening.get("shield") != 0 or hit.get("tick") != 16:
		return {}
	var incoming: Variant = hit.get("incoming")
	if not (incoming is int or incoming is float) or incoming < 0 or int(incoming) != incoming:
		return {}
	if not _pair(hit.get("remaining")) or not _pair(opening.get("remaining")):
		return {}
	var alive := 0
	for i in 2:
		var before: Dictionary = hit.remaining[i]
		var after: Dictionary = opening.remaining[i]
		if before.id != after.id or before.hp < after.hp:
			return {}
		if after.hp > 0:
			alive += 1
	return hit if opening.get("targets") == alive else {}


static func pair_hp(rows: Array) -> String:
	return "№%d · %d     №%d · %d" % [rows[0].id, rows[0].hp, rows[1].id, rows[1].hp]


static func _target(opening: Dictionary) -> Dictionary:
	var rows: Variant = opening.get("remaining")
	if not rows is Array or rows.size() != 1 or not rows[0] is Dictionary:
		return {}
	var target: Dictionary = rows[0]
	if int(opening.get("room", 0)) <= 0 or int(target.get("id", 0)) <= 0:
		return {}
	if int(target.get("hp", -1)) < 0 or int(target.get("shield", -1)) < 0:
		return {}
	return target


# The caller pairs snapshots of the same route, difficulty and formation.
# Omit the second snapshot on the map or after cancelling the comparison.
func present(current: Dictionary, proposed: Dictionary = {}) -> bool:
	hide()
	_label.text = ""
	_shields.clear()
	var before := _target(current)
	if before.is_empty():
		return false
	var hp := str(int(before.hp))
	var shield := str(int(before.shield))
	if not proposed.is_empty():
		var after := _target(proposed)
		if after.is_empty() or proposed.room != current.room or after.id != before.id:
			return false
		shield += " → %d" % int(after.shield)
		if before.hp != after.hp:
			hp += " → %d" % int(after.hp)
		_shields.append(int(after.shield))
	_shields.push_front(int(before.shield))
	_label.text = "Прогноз после залпа · зал %d\nЩит %s · здоровье %s" % [int(current.room), shield, hp]
	show()
	queue_redraw()
	return true


func _draw() -> void:
	var y := size.y * 0.5
	for i in _shields.size():
		var at := Vector2(34 if _shields.size() == 1 else 12 + 44 * i, y)
		var rim := PackedVector2Array([at + Vector2(-9, -10), at + Vector2(9, -10),
			at + Vector2(8, 4), at + Vector2(0, 11), at + Vector2(-8, 4), at + Vector2(-9, -10)])
		if _shields[i] > 0:
			draw_colored_polygon(rim.slice(0, 5), Color("#315471"))
			draw_line(at + Vector2(0, -7), at + Vector2(0, 6), ICE, 3, true)
		else:
			draw_line(at + Vector2(-9, 10), at + Vector2(10, -11), ICE, 2, true)
		draw_polyline(rim, ICE, 1.8, true)
	if _shields.size() == 2:
		draw_line(Vector2(26, y), Vector2(42, y), Color.WHITE, 2)
		draw_polyline(PackedVector2Array([Vector2(36, y - 5), Vector2(42, y),
			Vector2(36, y + 5)]), Color.WHITE, 2, true)
