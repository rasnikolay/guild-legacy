extends Control

const Company := preload("res://r02/insignia/company.gd")
const HERB := Color("#a0ffbd")

# One recorded action in the final room. Aggregate healing cannot identify
# its recipients or say whether the healer split the restoration.
var caption := ""
var _source := -1
var _amounts: Array[int] = []


func _init() -> void:
	custom_minimum_size = Vector2(52, 24)
	size_flags_horizontal = SIZE_SHRINK_BEGIN
	size_flags_vertical = SIZE_SHRINK_CENTER
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()


func present(member: Dictionary, members: Array) -> bool:
	hide()
	caption = ""
	_source = -1
	_amounts.clear()
	if not member.get("facts") is Dictionary:
		return false
	var hit: Variant = member.facts.get("best_heal")
	if not hit is Dictionary or int(hit.get("tick", -1)) < 76 or int(hit.get("action_id", 0)) <= 0:
		return false
	var names := {}
	for row in members:
		names[row.hero_id] = row.name
	if not names.has(member.get("hero_id")):
		return false
	var patients := [hit.get("primary")]
	if hit.get("extra") != null:
		patients.append(hit.extra)
	var labels := PackedStringArray()
	var total := 0
	for patient in patients:
		if not patient is Dictionary or not names.has(patient.get("hero_id")):
			return false
		if total > 0 and patient.hero_id == hit.primary.hero_id:
			return false
		var amount := int(patient.get("restored", 0))
		if amount < 1 or total + amount > 5:
			return false
		total += amount
		_amounts.append(amount)
		labels.append("%s +%d" % [names[patient.hero_id], amount])
	_source = Company.palette(names.keys())[member.hero_id]
	caption = "Лечение · шаг %d · %s → %s" % [hit.tick, member.name, ", ".join(labels)]
	show()
	queue_redraw()
	return true


func _draw() -> void:
	if _source < 0:
		return
	var origin := Vector2(10, 12)
	for i in _amounts.size():
		var point := Vector2(22, 12 if _amounts.size() == 1 else 6 + 12 * i)
		draw_line(origin, point, HERB, 2, true)
		for j in _amounts[i]:
			var leaf := point + Vector2(6 * j, 0)
			draw_colored_polygon(PackedVector2Array([leaf + Vector2(0, 4), leaf,
					leaf + Vector2(5, -4), leaf + Vector2(5, 0)]), HERB)
	Company.stamp(self, origin, _source, 9)
