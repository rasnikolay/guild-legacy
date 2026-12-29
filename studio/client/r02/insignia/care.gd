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


func clear() -> void:
	hide()
	caption = ""
	_source = -1
	_amounts.clear()


func present(member: Dictionary, members: Array, room_ticks: int) -> bool:
	clear()
	if not member.get("facts") is Dictionary or not member.get("healing") is Dictionary:
		return false
	var hit: Variant = member.facts.get("best_heal")
	if not hit is Dictionary or int(hit.get("tick", -1)) < 76 or int(hit.get("action_id", 0)) <= 0:
		return false
	if int(hit.tick) >= room_ticks or int(member.healing.get("uses", 0)) <= 0:
		return false
	var party := {}
	for row in members:
		if row.hero_id in party:
			return false
		party[row.hero_id] = row
	if not party.has(member.get("hero_id")):
		return false
	var patients := [hit.get("primary")]
	if hit.get("extra") != null:
		patients.append(hit.extra)
	var labels := PackedStringArray()
	var total := 0
	for patient in patients:
		if not patient is Dictionary or not party.has(patient.get("hero_id")):
			return false
		if total > 0 and patient.hero_id == hit.primary.hero_id:
			return false
		var amount := int(patient.get("restored", 0))
		var recipient: Dictionary = party[patient.hero_id]
		if amount < 1 or total + amount > 5 or not recipient.get("healing") is Dictionary:
			return false
		if amount > int(recipient.healing.get("received", 0)):
			return false
		total += amount
		_amounts.append(amount)
		labels.append("%s +%d" % [recipient.name, amount])
	# Campaign totals include earlier rooms and other applications.
	if total > int(member.healing.get("given", 0)):
		return false
	_source = Company.palette(party.keys())[member.hero_id]
	caption = "Одно лечение · шаг %d · %s → %s" % [hit.tick, member.name, ", ".join(labels)]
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
