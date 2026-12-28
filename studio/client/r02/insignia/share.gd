extends Control

const Company := preload("res://r02/insignia/company.gd")
const Ledger := preload("res://r02/insignia/ledger.gd")
const GOLD := Color("#ffcf82")
const MINT := Color("#87e3cb")

# The host displays caption first and can wrap names independently.
var caption := ""
var names := ""
var _emblems: Array[int] = []
var _selected := false
var _credited := false
var _pending := false


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size_flags_horizontal = SIZE_SHRINK_BEGIN
	size_flags_vertical = SIZE_SHRINK_CENTER
	clear()


func clear() -> void:
	hide()
	caption = ""
	names = ""
	accessibility_name = ""
	_emblems.clear()
	_selected = false
	_credited = false
	_pending = false


# A selected proposal is still conditional. It never supplies a receipt amount.
func preview(group: Dictionary, selected: bool = false) -> bool:
	clear()
	var gold: Variant = group.get("gold")
	if not (gold is int or gold is float) or gold <= 0 or int(gold) != gold:
		return false
	if not group.get("names") is Array or not _party(group.get("slots", []), group.names):
		return false
	_selected = selected
	caption = "При победе · %d золота" % int(gold)
	if selected:
		caption += " · выбран"
	_reveal()
	return true


# Tracking emits both arrays in plan order. A running series can already
# have paid out. Never fill gaps from the estimate or a treasury delta.
func tracked(focus: Dictionary, index: int) -> bool:
	clear()
	if not focus.get("distribution") is Dictionary:
		return false
	var groups: Array = focus.distribution.get("groups", [])
	if groups.size() != 2 or index not in [0, 1]:
		return false
	var group: Dictionary = groups[index]
	var facts: Variant = focus.get("contribution")
	if facts == null:
		return preview(group)
	if not facts is Dictionary or not facts.get("groups") is Array or facts.groups.size() != groups.size():
		return false
	var fact: Dictionary = facts.groups[index]
	if fact.get("expected_gold") != str(int(group.get("gold", -1))):
		return false
	if fact.get("status") == "unstarted":
		return preview(group)
	if not group.get("names") is Array or not _party(group.get("slots", []), group.names):
		return false
	_pending = true
	caption = "Нет подтверждения"
	if fact.get("status") in ["running", "done"] and fact.get("gold") is String and not fact.gold.is_empty():
		var running: bool = fact.status == "running"
		var known_metal: bool = fact.get("metal") is String and not fact.metal.is_empty()
		_credited = fact.gold != "0" or (known_metal and fact.metal != "0")
		if not known_metal:
			caption = ("В пути" if running else "Завершено") + " · золото %s · металл неизвестен" % fact.gold
		elif _credited:
			caption = ("В пути · " if running else "") + "Зачислено · %s золота · %s металла" % [fact.gold, fact.metal]
		else:
			caption = "В пути · пока без выдачи" if running else "Завершено без выдачи"
	_reveal()
	return true


# One recorded grant, never the projected balance or the total of several runs.
func receipt(view: Dictionary) -> bool:
	clear()
	if view.get("won") != true or not view.get("attempt_id") is String or view.attempt_id.is_empty():
		return false
	if not view.get("gold") is String or view.gold.is_empty():
		return false
	var ids: Array[String] = []
	var labels: Array[String] = []
	for member in view.get("members", []):
		ids.append(member.hero_id)
		labels.append(member.name)
	if not _party(view.get("slots", []), labels, ids):
		return false
	_credited = true
	caption = "Зачислено · " + view.gold
	_reveal()
	return true


func _reveal() -> void:
	accessibility_name = caption + " · " + names
	show()


func _party(slots: Array, labels: Array, recorded: Array = []) -> bool:
	if slots.size() != 5 or labels.is_empty() or labels.size() > 3:
		return false
	var ids: Array[String] = []
	for id in slots:
		if id == "":
			continue
		if not id is String or id in ids:
			return false
		ids.append(id)
	if ids.size() != labels.size() or (not recorded.is_empty() and ids != recorded):
		return false
	for label in labels:
		if not label is String or label.is_empty():
			return false
	var colors := Company.palette(ids)
	for id in ids:
		_emblems.append(colors[id])
	names = ", ".join(PackedStringArray(labels))
	custom_minimum_size = Vector2(28 + ids.size() * 24, 28)
	queue_redraw()
	return true


func _draw() -> void:
	if _emblems.is_empty():
		return
	var frame := Rect2(Vector2.ZERO, custom_minimum_size)
	draw_rect(frame, Company.INK)
	if _selected:
		draw_rect(frame.grow(-1), GOLD, false, 2)
	# A broken outline marks a possibility. Only a paid receipt gets a check.
	var at := Vector2(14, 14)
	if _credited:
		draw_circle(at, 9, MINT, true, -1, true)
		draw_polyline(PackedVector2Array([Vector2(8, 14), Vector2(12, 18),
				Vector2(20, 10)]), Company.INK, 2.5, true)
	elif _pending:
		draw_arc(at, 8, 0, TAU, 20, GOLD, 2, true)
		draw_line(at - Vector2(4, 0), at + Vector2(4, 0), GOLD, 2)
	else:
		Ledger.mark(self, at, "gold", true)
	for i in _emblems.size():
		Company.portrait(self, Vector2(38 + i * 24, 14), _emblems[i], 10)
